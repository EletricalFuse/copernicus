--!strict

local FileSystem = require("@lune/fs")
local Luau = require("@lune/luau")
local Roblox = require("@lune/roblox")

local Shared = setmetatable({}, {__index = function(_, Name) return Name end})
local Modules = {}

local function LoadShared(Name)
	if Modules[Name] then
		return Modules[Name]
	end

	Modules[Name] = Luau.load(FileSystem.readFile("ReplicatedStorage/EarthShared/" .. Name .. ".luau"), {
		debugName   = Name,
		environment = {
			script  = {Parent = Shared},
			require = LoadShared,
		},
	})()

	return Modules[Name]
end

local Config = LoadShared("Config")
local TileMath = LoadShared("TileMath")

local Mesh = {
	Tile = {
		Id     = "0:0@30",
		Column = 0,
		Row    = 0,
		MinX   = 0,
		MinZ   = 0,
		Size   = 30,
	},

	Positions = {
		{X = 0, Y = 3600, Z = 0},
		{X = 30, Y = 3600, Z = 0},
		{X = 0, Y = 3600, Z = 30},
		{X = 30, Y = 3610, Z = 30},
	},

	Normals = {
		{X = 0, Y = 1, Z = 0},
		{X = -0.1, Y = 1, Z = -0.1},
		{X = -0.1, Y = 1, Z = -0.1},
		{X = -0.3, Y = 1, Z = -0.3},
	},

	Colors               = {1, 2, 3, 1},
	Indices              = {1, 3, 2, 2, 3, 4},
	SurfaceVertexCount   = 4,
	SurfaceTriangleCount = 2,
	MinHeight            = 3600,
	MaxHeight            = 3610,
}

local function Build(Settings, Options)
	Options = Options or {}
	local Now = 0
	local Clock = {clock = function() return Now end}
	local Profiler = Luau.load(FileSystem.readFile("ServerScriptService/EarthServer/BuildProfiler.luau"), {
		environment = {os = Clock},
	})()
	local Profile = if Settings.ProfileBuild then Profiler.New(Now) else nil
	local Budget = Luau.load(FileSystem.readFile("ServerScriptService/EarthServer/Budget.luau"), {
		environment = {os = Clock, task = {wait = function() Now += 0.005 end}},
	})()
	local Current = true
	local Steps = 0
	local Step = Budget.New(1.5, function() return Current end,
		if Profile then function(Milliseconds) Profile:RecordYield(Milliseconds) end else nil)
	local function Checkpoint()
		Steps += 1
		if Steps == Options.CancelCheckpoint then Current = false end
		Step(true)
	end
	local Editable = {
		Positions = {},
		Colors    = {},
		Normals   = {},
		Faces     = {},
		Destroyed = false,
	}

	function Editable:AddVertex(Position)
		Now += 0.0002
		table.insert(self.Positions, Position)
		return #self.Positions
	end

	function Editable:AddColor(Color, Alpha)
		Now += 0.0001
		table.insert(self.Colors, {Color = Color, Alpha = Alpha})
		return #self.Colors
	end

	function Editable:AddNormal(Normal)
		Now += 0.0001
		table.insert(self.Normals, {Vector = Normal, Automatic = Normal == nil})
		return #self.Normals
	end

	function Editable:AddTriangle(First, Second, Third)
		Now += 0.0003
		table.insert(self.Faces, {Vertices = {First, Second, Third}})
		return #self.Faces
	end

	function Editable:SetFaceNormals(Face, NormalIds)
		Now += 0.0001
		self.Faces[Face].Normals = NormalIds
	end

	function Editable:SetFaceColors(Face, ColorIds)
		Now += 0.0001
		self.Faces[Face].Colors = ColorIds
	end

	function Editable:GetSize()
		Now += 0.0001
		return Roblox.Vector3.new(30, 10, 30)
	end

	function Editable:Destroy()
		Now += 0.0002
		self.Destroyed = true
	end

	local Part = {Attributes = {}, Destroyed = false}
	function Part:Destroy() self.Destroyed = true end

	function Part:SetAttribute(Name, Value)
		Now += 0.0001
		self.Attributes[Name] = Value
	end

	local AssetService = {}

	function AssetService:CreateEditableMesh()
		Now += 0.001
		if Options.Fail == "Allocate" then return nil end
		return Editable
	end

	function AssetService:CreateDataModelContentAsync(Content)
		Now += 0.007
		assert(Content == Editable)
		for _, Face in Editable.Faces do
			assert(#Face.Normals == 3, "Normals must be assigned before static baking")
		end
		return if Options.Fail == "Bake" then "Failure" else "Success", Content
	end

	function AssetService:CreateMeshPartAsync(Content, Options)
		Now += 0.011
		assert(Content == Editable)
		Part.Options = Options
		return Part
	end

	local Builder = Luau.load(FileSystem.readFile("ServerScriptService/EarthServer/MeshBuilder.luau"), {
		debugName   = "MeshBuilder",
		environment = {
			require = LoadShared,
			os      = Clock,
			Vector3 = Roblox.Vector3,
			Color3  = Roblox.Color3,
			CFrame  = Roblox.CFrame,
			Content = {fromObject = function(Object) return Object end},
			Enum    = {
				CreateContentResult = {Success = "Success"},
				CollisionFidelity   = Roblox.Enum.CollisionFidelity,
				RenderFidelity      = {Precise = "Precise"},
				Material            = {SmoothPlastic = "SmoothPlastic"},
			},
			game = {
				GetService = function(_, Name)
					if Name == "AssetService" then
						return AssetService
					end
					return {WaitForChild = function() return Shared end}
				end,
			},
		},
	})()

	if Options.Fail == "MeshPart" then
		AssetService.CreateMeshPartAsync = function() error("test MeshPart failure") end
	end
	local Success, Result = pcall(Builder.Build, Mesh, Settings, Checkpoint, Profile)
	if Options.ExpectFailure then
		assert(not Success)
		return Editable, Part, nil, Steps, Result
	end
	assert(Success, tostring(Result))
	assert(Result == Part)
	assert(Editable.Destroyed, "Temporary EditableMesh must be released")
	return Editable, Part, if Profile then Profile:Finish(Now) else nil, Steps
end

assert(Config.Resolve().FlatShading == true)
assert(Config.Resolve({FlatShading = false}).FlatShading == false)
assert(not pcall(Config.Resolve, {FlatShading = "Flat"}))
print("PASS flat shading defaults and setting validation")

assert(Config.Defaults.CollisionFidelity == "PreciseConvexDecomposition")
assert(Config.Resolve().CollisionFidelity == "PreciseConvexDecomposition")
assert(Config.Resolve({CollisionFidelity = "Default"}).CollisionFidelity == "Default")
for _, Invalid in {"Hull", "Box", "Tunable", "default", "", "Unknown", 0, false, Roblox.Enum.CollisionFidelity.Default} do
	assert(not pcall(Config.Resolve, {CollisionFidelity = Invalid}), "Invalid collision setting must fail before building")
end
print("PASS collision fidelity preserves the precise default and rejects unsupported values and types")

local Flat, FlatPart = Build(Config.Resolve())
local Seen = {}

for _, Face in Flat.Faces do
	local NormalId = Face.Normals[1]
	assert(Face.Normals[2] == NormalId and Face.Normals[3] == NormalId)
	assert(not Seen[NormalId], "Adjacent faces must not share a normal ID")
	assert(Flat.Normals[NormalId].Automatic, "Flat normals must follow actual transformed triangle geometry")
	Seen[NormalId] = true
end

assert(#Flat.Normals == #Flat.Faces)
assert(FlatPart.Attributes.FlatShading == true)
print("PASS one unique automatic normal per face before baking")

local Smooth, SmoothPart = Build(Config.Resolve({FlatShading = false}))

assert(#Smooth.Normals == #Mesh.Positions)
assert(Smooth.Faces[1].Normals[3] == Smooth.Faces[2].Normals[1])
assert(Smooth.Faces[1].Normals[2] == Smooth.Faces[2].Normals[2])
assert(SmoothPart.Attributes.FlatShading == false)

for _, Normal in Smooth.Normals do
	assert(not Normal.Automatic and math.abs(Normal.Vector.Magnitude - 1) < 1e-6)
end
print("PASS smooth shading retains shared vertex normals")

Mesh.FaceColors = {4, 0}
Mesh.WaterTriangleCount = 1
local Wet, WetPart = Build(Config.Resolve({FlatShading = false}))
for Corner = 1, 3 do
	assert(Wet.Faces[1].Colors[Corner] == 4)
	assert(Wet.Normals[Wet.Faces[1].Normals[Corner]].Automatic)
	assert(Wet.Faces[2].Colors[Corner] == Smooth.Faces[2].Colors[Corner])
end
assert(WetPart.Anchored and WetPart.CanCollide and WetPart.CanQuery)
assert(WetPart.Attributes.WaterTriangles == 1)
Mesh.FaceColors, Mesh.WaterTriangleCount = nil, nil
print("PASS lake faces stay blue and flat without color bleeding, and retain solid collision")

assert(#Flat.Positions == #Smooth.Positions and #Flat.Faces == #Smooth.Faces)
assert(FlatPart.Options.CollisionFidelity == SmoothPart.Options.CollisionFidelity)

for Index, Position in Flat.Positions do
	assert(Position == Smooth.Positions[Index])
end

for Index, Face in Flat.Faces do
	for Corner = 1, 3 do
		assert(Face.Vertices[Corner] == Smooth.Faces[Index].Vertices[Corner])
		assert(Face.Colors[Corner] == Smooth.Faces[Index].Colors[Corner])
	end
end

assert(TileMath.CacheKey("fixture", Mesh.Tile, Config.Resolve())
	== TileMath.CacheKey("fixture", Mesh.Tile, Config.Resolve({FlatShading = false})))
print("PASS shading changes preserve geometry, colors, collision options, and geometry cache keys")

local SteepSettings = Config.Resolve({ElevationExaggeration = 1.5})
local Steep, SteepPart = Build(SteepSettings)
assert(SteepPart.Attributes.ElevationExaggeration == 1.5)
for Index, Position in Flat.Positions do
	local OriginalWorld = FlatPart.CFrame:PointToWorldSpace(Position)
	local SteepWorld = SteepPart.CFrame:PointToWorldSpace(Steep.Positions[Index])
	assert(OriginalWorld.X == SteepWorld.X and OriginalWorld.Z == SteepWorld.Z)
	assert(math.abs(SteepWorld.Y - (SteepSettings.WorldOffsetY
		+ (OriginalWorld.Y - SteepSettings.WorldOffsetY) * 1.5)) < 1e-5)
end
assert(not pcall(Build, Config.Resolve({ElevationExaggeration = 300})))
print("PASS vertical exaggeration transforms rendered vertices around the shared origin and enforces height limits")

local Profiled, ProfiledPart, Sample, ProfiledSteps = Build(Config.Resolve({ProfileBuild = true}))
local Baseline, BaselinePart, DisabledSample, BaselineSteps = Build(Config.Resolve())
assert(DisabledSample == nil and ProfiledSteps == BaselineSteps and ProfiledSteps == 5)
local Expected = {Setup = 1.4, Vertices = 0.8, Faces = 1.2, Bake = 7, MeshPart = 11, Finalize = 1.0, Cleanup = 0.2, Publish = 0, Other = 0}
for Name, Milliseconds in Expected do
	assert(math.abs(Sample.Milliseconds[Name] - Milliseconds) < 1e-8, Name)
end
assert(math.abs(Sample.TotalMilliseconds - 47.6) < 1e-8)
assert(math.abs(Sample.YieldMilliseconds - 25) < 1e-8 and Sample.YieldCount == 5)
for Index, Position in Baseline.Positions do assert(Profiled.Positions[Index] == Position) end
for Index, Face in Baseline.Faces do
	for Corner = 1, 3 do
		assert(Profiled.Faces[Index].Vertices[Corner] == Face.Vertices[Corner])
		assert(Profiled.Faces[Index].Normals[Corner] == Face.Normals[Corner])
		assert(Profiled.Faces[Index].Colors[Corner] == Face.Colors[Corner])
	end
end
for Name, Value in BaselinePart.Attributes do assert(ProfiledPart.Attributes[Name] == Value) end
assert(ProfiledPart.Options.CollisionFidelity == BaselinePart.Options.CollisionFidelity)
assert(ProfiledPart.Options.RenderFidelity == BaselinePart.Options.RenderFidelity)
assert(ProfiledPart.Size == BaselinePart.Size and ProfiledPart.CFrame == BaselinePart.CFrame)
assert(TileMath.CacheKey("fixture", Mesh.Tile, Config.Resolve())
	== TileMath.CacheKey("fixture", Mesh.Tile, Config.Resolve({ProfileBuild = true})))
assert(not pcall(Config.Resolve, {ProfileBuild = "yes"}))
print("PASS build profiling separates exact mock phase times and actual budget waits without changing mesh output or checkpoints")

local function AssertEqual(Actual, Expected)
	if type(Expected) ~= "table" then
		assert(Actual == Expected)
		return
	end
	assert(type(Actual) == "table")
	for Key, Value in Expected do AssertEqual(Actual[Key], Value) end
	for Key in Actual do assert(Expected[Key] ~= nil) end
end

for _, Enabled in {false, true} do
	for _, FlatShading in {false, true} do
		local PreciseSettings = Config.Resolve({FlatShading = FlatShading, ProfileBuild = Enabled})
		local DefaultSettings = table.clone(PreciseSettings)
		DefaultSettings.CollisionFidelity = "Default"
		DefaultSettings = Config.Resolve(DefaultSettings)
		local PreciseMesh, PrecisePart, PreciseSample, PreciseSteps = Build(PreciseSettings)
		local DefaultMesh, DefaultPart, DefaultSample, DefaultSteps = Build(DefaultSettings)
		assert(PrecisePart.Options.CollisionFidelity == Roblox.Enum.CollisionFidelity.PreciseConvexDecomposition)
		assert(DefaultPart.Options.CollisionFidelity == Roblox.Enum.CollisionFidelity.Default)
		assert(PrecisePart.Options.RenderFidelity == "Precise" and DefaultPart.Options.RenderFidelity == "Precise")
		assert(PreciseSteps == DefaultSteps)
		AssertEqual(DefaultSample, PreciseSample)
		for _, Name in {"Positions", "Normals", "Colors", "Faces"} do
			AssertEqual(DefaultMesh[Name], PreciseMesh[Name])
		end
		for _, Name in {"Size", "CFrame", "Anchored", "CanCollide", "CanTouch", "CanQuery", "Material", "Color", "Attributes"} do
			AssertEqual(DefaultPart[Name], PrecisePart[Name])
		end
		assert(DefaultPart.CanCollide and DefaultPart.CanQuery and not DefaultPart.CanTouch)
		assert(TileMath.CacheKey("fixture", Mesh.Tile, DefaultSettings)
			== TileMath.CacheKey("fixture", Mesh.Tile, PreciseSettings))
	end
end
print("PASS collision selection changes only the API collision option, preserving shading, geometry, properties, cache keys, and profiling")

for _, Fidelity in {"PreciseConvexDecomposition", "Default"} do
	for _, Enabled in {false, true} do
		local Settings = Config.Resolve({CollisionFidelity = Fidelity, ProfileBuild = Enabled})
		for _, Failure in {"Allocate", "Bake", "MeshPart"} do
			local Released, Rejected = Build(Settings, {Fail = Failure, ExpectFailure = true})
			assert(Released.Destroyed == (Failure ~= "Allocate") and not Rejected.Destroyed)
		end
		local Released, Rejected = Build(Settings, {CancelCheckpoint = 5, ExpectFailure = true})
		assert(Released.Destroyed and Rejected.Destroyed)
	end
end
print("PASS both collision modes preserve allocation/baking failure cleanup and cancellation after MeshPart creation")
