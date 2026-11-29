--!strict
local Placement = require(game:GetService("ReplicatedStorage"):WaitForChild("EarthShared"):WaitForChild("FoliagePlacement"))
local Variation = {Version = "pine-canopy-pivot-v3"}

local function Finite(Value)
	return type(Value) == "number" and Value == Value and math.abs(Value) < math.huge
end

local function Range(Model, Name, DefaultMin, DefaultMax, Lower, Upper, Issues)
	local Min, Max = Model:GetAttribute(Name .. "Min"), Model:GetAttribute(Name .. "Max")
	if Min == nil then Min = DefaultMin end
	if Max == nil then Max = DefaultMax end
	if not Finite(Min) or not Finite(Max) or Min > Max or Min < Lower or Max > Upper then
		table.insert(Issues, Name .. " range invalid; using defaults")
		return DefaultMin, DefaultMax
	end
	return Min, Max
end

-- Use the server's final supporting face, including its flat RGB color.
-- Rock, brown imagery and older candidates retain the authored foliage color.
function Variation.GroundColor(Candidate)
	local Surface, Packed = Candidate[7], Candidate[8]
	if not Finite(Packed) or Packed < 0 or Packed > 16777215 or Packed % 1 ~= 0 then return nil, "Original" end
	local Color = Color3.fromRGB(math.floor(Packed / 65536), math.floor(Packed / 256) % 256, Packed % 256)
	local _, Saturation, Value = Color:ToHSV()
	if Surface == "Snow" then
		return if Saturation <= 0.25 and Value >= 0.65 then Color else Color3.fromRGB(222, 235, 245), "Snow"
	end
	if Surface == "Grass" then
		-- Imagery and land-cover are separate sources: forest-class faces can be snowy.
		if Saturation <= 0.2 and Value >= 0.7 then return Color, "Snow" end
		if Color.G > Color.R * 1.05 and Color.G > Color.B * 1.05 then return Color, "Green" end
	end
	return nil, "Original"
end

function Variation.Resolve(Model, Candidate, Definition)
	local Issues = {}
	local X, Z = math.floor(Candidate[2] * 100), math.floor(Candidate[4] * 100)
	local function Pick(Name, DefaultMin, DefaultMax, Lower, Upper, Channel)
		local Min, Max = Range(Model, Name, DefaultMin, DefaultMax, Lower, Upper, Issues)
		return Min + (Max - Min) * Placement.Random(X, Z, 0, Channel)
	end
	local Scale = Pick("Scale", 0.75, 1.25, 0.0001, math.huge, 8)
	local Yaw = Pick("Rotation", 0, 360, -math.huge, math.huge, 9)
	local Tilt = Pick("Tilt", 0, 5, 0, 90, 10)
	local Direction = Placement.Random(X, Z, 0, 11) * 360
	local Hue = Pick("FoliageHue", -5, 5, -180, 180, 12)
	local Inherit = Model:GetAttribute("InheritGroundColor")
	if Inherit == nil then Inherit = Definition and Definition.InheritGroundColor == true end
	if type(Inherit) ~= "boolean" and Inherit ~= nil then
		table.insert(Issues, "InheritGroundColor must be boolean; using catalog default")
		Inherit = Definition and Definition.InheritGroundColor == true
	end
	local GroundColor, ColorSource = nil, "Original"
	if Inherit then GroundColor, ColorSource = Variation.GroundColor(Candidate) end
	local Axis = Vector3.new(math.cos(math.rad(Direction)), 0, math.sin(math.rad(Direction)))
	return {Scale = Scale, RotationDegrees = Yaw, TiltDegrees = Tilt, TiltDirectionDegrees = Direction,
		HueDegrees = Hue, GroundColor = GroundColor, ColorSource = ColorSource,
		Orientation = CFrame.Angles(0, math.rad(Yaw), 0) * CFrame.fromAxisAngle(Axis, math.rad(Tilt))}, Issues
end

function Variation.TrunkGeometry(Model, Name)
	local Wood = Model:FindFirstChild(Name, true)
	if not Wood or not Wood:IsA("BasePart") then return nil end
	local Frame, Half = Model:GetPivot():ToObjectSpace(Wood.CFrame), Wood.Size / 2
	local Points={}
	for _,X in {-Half.X,Half.X} do for _,Y in {-Half.Y,Half.Y} do for _,Z in {-Half.Z,Half.Z} do
		table.insert(Points,{Position=Frame:PointToWorldSpace(Vector3.new(X,Y,Z)),Base=Y==-Half.Y})
	end end end
	return Points
end

function Variation.TrunkBounds(Model, Name, Parameters, Geometry)
	local Points=Geometry or Variation.TrunkGeometry(Model,Name)
	if not Points then return nil end
	local Bounds = {MinX = math.huge, MaxX = -math.huge, MinY = math.huge,
		MinZ = math.huge, MaxZ = -math.huge, BaseMaxY = -math.huge}
	for _,Corner in Points do
		local Point = Parameters.Orientation:VectorToWorldSpace(Corner.Position * Parameters.Scale)
		Bounds.MinX, Bounds.MaxX = math.min(Bounds.MinX, Point.X), math.max(Bounds.MaxX, Point.X)
		Bounds.MinZ, Bounds.MaxZ = math.min(Bounds.MinZ, Point.Z), math.max(Bounds.MaxZ, Point.Z)
		Bounds.MinY = math.min(Bounds.MinY, Point.Y)
		-- Bury even the highest corner of the tilted bottom face.
		if Corner.Base then Bounds.BaseMaxY = math.max(Bounds.BaseMaxY, Point.Y) end
	end
	return Bounds
end

function Variation.Color(BaseColor, HueDegrees)
	local Hue, Saturation, Value = BaseColor:ToHSV()
	return Color3.fromHSV((Hue + HueDegrees / 360) % 1, Saturation, Value)
end

function Variation.Apply(Model, Template, Parameters, ColorPart, Defaults)
	Model:ScaleTo(Template:GetScale() * Parameters.Scale)
	for _, Part in Model:GetDescendants() do
		if Part:IsA("BasePart") then
			local Original=if Defaults then Defaults[Part] else nil
			if Original then
				Part.Color=Original.Color
				if Part:IsA("UnionOperation") then Part.UsePartColor=Original.UsePartColor end
			end
			Part.Anchored, Part.CanCollide, Part.CanTouch, Part.CanQuery = true, false, false, false
			if Part.Name == ColorPart and (Parameters.GroundColor or Parameters.HueDegrees ~= 0) then
				Part.Color = Variation.Color(Parameters.GroundColor or Part.Color, Parameters.HueDegrees)
				if Part:IsA("UnionOperation") then Part.UsePartColor = true end
			end
		end
	end
	for Name, Value in {VariationScale = Parameters.Scale, RotationDegrees = Parameters.RotationDegrees,
		TiltDegrees = Parameters.TiltDegrees, TiltDirectionDegrees = Parameters.TiltDirectionDegrees,
		FoliageHueDegrees = Parameters.HueDegrees, FoliageColorSource = Parameters.ColorSource} do Model:SetAttribute(Name, Value) end
end

return table.freeze(Variation)
