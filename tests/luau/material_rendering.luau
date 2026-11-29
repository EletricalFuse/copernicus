--!strict

local FileSystem = require("@lune/fs")
local Luau = require("@lune/luau")
local Roblox = require("@lune/roblox")

local function Node(Path)
	return setmetatable({Path = Path}, {__index = function(_, Name)
		if Name == "WaitForChild" then return function(_, Child) return Node(Path .. "/" .. Child) end end
		return Node(if Name == "Parent" then string.match(Path, "^(.*)/[^/]+$") or "" else Path .. "/" .. Name)
	end})
end

local Control
local AssetService = {}
local Modules, Sources = {}, {}
local Load

local function NewInstance(ClassName)
	local Object = {ClassName = ClassName, Attributes = {}, Destroyed = false, Transparency = 0, CastShadow = true}
	function Object:SetAttribute(Name, Value) self.Attributes[Name] = Value end
	function Object:GetAttributes() return table.clone(self.Attributes) end
	function Object:Destroy()
		self.Destroyed, self.Parent = true, nil
		for _, Child in Control.Objects do
			if Child.Parent == self then Child:Destroy() end
		end
	end
	table.insert(Control.Objects, Object)
	return Object
end

Load = function(Reference)
	local Path = if type(Reference) == "string" then Reference else Reference.Path .. ".luau"
	if Modules[Path] then return Modules[Path] end
	Modules[Path] = Luau.load(Sources[Path] or FileSystem.readFile(Path), {
		debugName   = Path,
		environment = {
			script   = Node(string.gsub(Path, "%.luau$", "")),
			require  = Load,
			Instance = {new = NewInstance},
			Vector3  = Roblox.Vector3,
			Color3   = Roblox.Color3,
			CFrame   = Roblox.CFrame,
			os = setmetatable({clock = function() return if Control and Control.Clock ~= nil then Control.Clock else os.clock() end}, {__index=os}),
			Content  = {fromObject = function(Object) return Object end},
			Enum     = {
				CreateContentResult = {Success = "Success"},
				CollisionFidelity   = Roblox.Enum.CollisionFidelity,
				RenderFidelity      = Roblox.Enum.RenderFidelity,
				Material            = Roblox.Enum.Material,
			},
			game = {GetService = function(_, Name)
				return if Name == "AssetService" then AssetService else Node(Name)
			end},
		},
	})()
	return Modules[Path]
end

function AssetService:CreateEditableMesh()
	Control.Allocations += 1
	if Control.Fail == "Allocate" and Control.Allocations == Control.FailAt then return nil end
	local Editable = {
		Ordinal   = Control.Allocations,
		Positions = {},
		Colors    = {},
		Normals   = {},
		Faces     = {},
		Destroyed = false,
		ShadeCalls = 0,
	}
	function Editable:AddVertex(Position) table.insert(self.Positions, Position); return #self.Positions end
	function Editable:AddColor(Color) self.ShadeCalls += 1; table.insert(self.Colors, Color); return #self.Colors end
	function Editable:AddNormal(Normal)
		self.ShadeCalls += 1
		table.insert(self.Normals, {Vector = Normal, Automatic = Normal == nil})
		return #self.Normals
	end
	function Editable:AddTriangle(First, Second, Third)
		for _, Vertex in {First, Second, Third} do
			self.Colors[-Vertex] = self.Colors[-Vertex] or Roblox.Color3.new(1,1,1)
			self.Normals[-Vertex] = self.Normals[-Vertex] or {Automatic=true}
		end
		table.insert(self.Faces, {Vertices = {First, Second, Third},
			Normals={-First,-Second,-Third}, Colors={-First,-Second,-Third}})
		return #self.Faces
	end
	function Editable:SetFaceNormals(Face, Normals) self.ShadeCalls += 1; self.Faces[Face].Normals = Normals end
	function Editable:SetFaceColors(Face, Colors) self.ShadeCalls += 1; self.Faces[Face].Colors = Colors end
	function Editable:RemoveUnused()
		error("Attribute cleanup must remain disabled for this benchmark")
	end
	function Editable:GetSize()
		local Minimum = Roblox.Vector3.new(math.huge, math.huge, math.huge)
		local Maximum = -Minimum
		for _, Position in self.Positions do
			Minimum = Minimum:Min(Position)
			Maximum = Maximum:Max(Position)
		end
		return Maximum - Minimum
	end
	function Editable:Destroy() self.Destroyed = true end
	table.insert(Control.Editables, Editable)
	return Editable
end

function AssetService:CreateDataModelContentAsync(Editable)
	if Control.Clock then Control.Clock += 0.007 end
	for _, Face in Editable.Faces do
		assert(#Face.Normals == 3 and #Face.Colors == 3)
	end
	return if Control.Fail == "Bake" and Editable.Ordinal == Control.FailAt then "Failure" else "Success", Editable
end

function AssetService:CreateMeshPartAsync(Editable, Options)
	if Control.Clock then Control.Clock += 0.011 end
	if Control.Fail == "MeshPart" and Editable.Ordinal == Control.FailAt then error("Test mesh part failure") end
	local Part = NewInstance("MeshPart")
	Part.Editable, Part.Options = Editable, Options
	table.insert(Control.Parts, Part)
	return Part
end

local Config = Load("ReplicatedStorage/EarthShared/Config.luau")
local TileMath = Load("ReplicatedStorage/EarthShared/TileMath.luau")
local SurfaceRules = Load("ReplicatedStorage/EarthShared/SurfaceRules.luau")
local MaterialRules = Load("ReplicatedStorage/EarthShared/MaterialRules.luau")
local MaterialGroups = Load("ReplicatedStorage/EarthShared/MaterialGroups.luau")
local MeshAssembly = Load("ReplicatedStorage/EarthShared/MeshAssembly.luau")
local ChunkBuilder = Load("ServerScriptService/EarthServer/ChunkBuilder.luau")
local BuildProfiler = Load("ServerScriptService/EarthServer/BuildProfiler.luau")
local RenderMetrics = Load("ServerScriptService/EarthServer/RenderMetrics.luau")

local Mesh = {
	Tile = {Id = "-1:2@1920", Column = -1, Row = 2, MinX = -1920, MinZ = 3840, Size = 1920},
	Positions = {
		{X = 10, Y = 100, Z = 50}, {X = 30, Y = 110, Z = 50}, {X = 10, Y = 100, Z = 90},
		{X = 500, Y = 100, Z = 300}, {X = 550, Y = 180, Z = 300}, {X = 500, Y = 110, Z = 400},
		{X = 1000, Y = 80, Z = 1000}, {X = 1150, Y = 80, Z = 1000}, {X = 1000, Y = 80, Z = 1080},
		{X = 0, Y = 0, Z = 0}, {X = 1920, Y = 0, Z = 0}, {X = 0, Y = 0, Z = 1920},
	},
	Normals              = table.create(12, {X = 0, Y = 1, Z = 0}),
	Colors               = {1, 2, 3, 2, 3, 1, 3, 2, 1, 2, 2, 2},
	Indices              = {1, 3, 2, 4, 6, 5, 7, 9, 8, 10, 11, 12},
	FaceColors           = {0, 0, 4, 0},
	FaceSurfaces         = {"Grass", "Rock", "Water", "Rock"},
	SurfaceVertexCount   = 9,
	SurfaceTriangleCount = 3,
	WaterTriangleCount   = 1,
	MinHeight            = 0,
	MaxHeight            = 180,
}

local function Checkpoint()
	Control.Checkpoints += 1
	if Control.CancelAt == Control.Checkpoints
		or (Control.CancelAfterPart and #Control.Parts >= Control.CancelAfterPart) then error("Test cancellation") end
end

local function Reset(Options)
	Control = {Objects = {}, Parts = {}, Editables = {}, Allocations = 0, Checkpoints = 0}
	for Name, Value in Options or {} do Control[Name] = Value end
end

local function Settings(Mode, Steepness, FlatShading)
	return Config.Resolve({
		RenderMode            = Mode,
		StudsPerMeter         = 0.2,
		ElevationOriginMeters = 50,
		WorldOffsetX          = 20,
		WorldOffsetY          = 100,
		WorldOffsetZ          = -40,
		ElevationExaggeration = Steepness or 1,
		FlatShading           = FlatShading ~= false,
		CollisionFidelity     = "Default",
	})
end

local function Build(Mode, Steepness, FlatShading)
	Reset()
	local Profile = BuildProfiler.New(os.clock())
	local Chunk, Metrics = ChunkBuilder.Build(Mesh, Settings(Mode, Steepness, FlatShading), Checkpoint, Profile)
	local Sample = Profile:Finish(os.clock())
	local Sum = Sample.YieldMilliseconds
	for _, Milliseconds in Sample.Milliseconds do Sum += Milliseconds end
	assert(math.abs(Sum - Sample.TotalMilliseconds) < 0.0001)
	for _, Editable in Control.Editables do assert(Editable.Destroyed) end
	return Chunk, Metrics, Control
end

local function Faces(Parts)
	local Result = {}
	for _, Part in Parts do
		if Part.Transparency == 1 then continue end
		for _, Face in Part.Editable.Faces do
			local Corners = {}
			for Corner, Vertex in Face.Vertices do
				local Position = Part.CFrame:PointToWorldSpace(Part.Editable.Positions[Vertex])
				local Color = Part.Editable.Colors[Face.Colors[Corner]]
				local Normal = Part.Editable.Normals[Face.Normals[Corner]]
				table.insert(Corners, string.format("%.4f/%.4f/%.4f:%.3f/%.3f/%.3f",
					Position.X, Position.Y, Position.Z, Color.R, Color.G, Color.B)
					.. (if Normal.Automatic then ":auto" else tostring(Normal.Vector)))
			end
			table.insert(Result, table.concat(Corners, ";"))
		end
	end
	table.sort(Result)
	return table.concat(Result, "\n")
end

assert(Config.Resolve().RenderMode == "Grouped")
assert(Config.Resolve({RenderMode = "Single"}).RenderMode == "Single")
for _, Value in {false, 1, "grouped", "", "Unknown"} do assert(not pcall(Config.Resolve, {RenderMode = Value})) end
assert(TileMath.CacheKey("test", Mesh.Tile, Settings("Single")) == TileMath.CacheKey("test", Mesh.Tile, Settings("Grouped")))
local Presets = Load("ReplicatedStorage/EarthShared/TestPresets.luau")
assert(Presets.GetMaterials().RenderMode == "Grouped")
assert(Presets.GetStartup().RenderMode == Presets.MaterialTest.RenderMode)
assert(Presets.GetOnDemand("https://terrain.example", 46.498, 7.727).RenderMode == "Grouped")
local ExplicitSingle = Presets.GetOnDemand("https://terrain.example", 46.498, 7.727, 2000, "Auto", "Single")
assert(ExplicitSingle.RenderMode == "Single")
assert(Presets.Get(20000).RenderMode == "Single")
assert(Presets.Get(2000, "Grouped").RenderMode == "Grouped")
local Historical = Presets.OnDemand
local HistoricalSettings = Presets.GetOnDemand(Historical.ServiceUrl, Historical.Latitude, Historical.Longitude,
	Historical.RadiusMeters, Historical.ElevationProvider, Historical.RenderMode)
assert(HistoricalSettings.RenderMode == "Single" and #TileMath.Plan(HistoricalSettings) == 384)
print("PASS Grouped is preferred while explicit Single and historical 20 km baselines remain available")
local SinglePreset, GroupedPreset = Presets.GetMaterials("Single"), Presets.GetMaterials("Grouped")
assert(SinglePreset.RegionRadiusMeters == 2000 and SinglePreset.WaterMode == "Lakes")
for Name, Value in SinglePreset do
	assert(Name == "RenderMode" or GroupedPreset[Name] == Value)
end
assert(#TileMath.Plan(SinglePreset) == 12 and #TileMath.Plan(GroupedPreset) == 12)
local Large = table.clone(Presets.Get(20000))
assert(#TileMath.Plan(Config.Resolve(Large)) == 384)
Large.RenderMode = "Grouped"
assert(not pcall(TileMath.Plan, Config.Resolve(Large)), "Duplicated render geometry must obey the region triangle budget")
print("PASS material presets differ only in rendering, retain 2 km lakes, and share geometry cache keys")

assert(SurfaceRules.ClassifySurface(100, 1) == "Grass")
assert(SurfaceRules.ClassifySurface(100, 0.5) == "Rock")
assert(SurfaceRules.ClassifySurface(4000, 1) == "Snow")
for _, Case in {{Height = 100, Slope = 0, Surface = "Grass"}, {Height = 100, Slope = 2, Surface = "Rock"},
	{Height = 4000, Slope = 0, Surface = "Snow"}} do
	local Grid = {MinX = 0, MinZ = 0, Spacing = 30, Width = 2, Height = 2,
		Heights = {Case.Height, Case.Height + Case.Slope * 30, Case.Height, Case.Height + Case.Slope * 30}}
	local Data = {Grid = Grid, Tile = {Id = "test", MinX = 0, MinZ = 0, Size = 30}}
	local Output = MeshAssembly.Build(Data, Config.Resolve(),
		{{X = 0, Z = 0}, {X = 30, Z = 0}, {X = 30, Z = 30}, {X = 0, Z = 30}}, {1, 4, 2, 2, 4, 3}, {1, 2, 3, 4}, function() end)
	assert(#Output.FaceSurfaces == #Output.Indices / 3)
	assert(Output.FaceSurfaces[1] == Case.Surface and Output.FaceSurfaces[2] == Case.Surface)
	for Face = 3, #Output.FaceSurfaces do assert(Output.FaceSurfaces[Face] == "Rock") end
end
print("PASS semantic surface tags cover ground, snow, rock, skirts and bottoms independently of rendering")

local Groups = MaterialGroups.Partition(Mesh, function() end)
assert(#Groups == 3 and Groups[1].Options.SurfaceType == "Grass" and Groups[2].Options.SurfaceType == "Rock"
	and Groups[3].Options.SurfaceType == "Water")
assert(#Groups[1].Mesh.Positions == 3 and #Groups[2].Mesh.Positions == 6 and #Groups[3].Mesh.Positions == 3)
assert(Groups[3].Options.Center.X == 1075 and Groups[3].Options.Center.Y == 80 and Groups[3].Options.Center.Z == 1040)
assert(Groups[2].Mesh.SurfaceTriangleCount == 1 and Groups[2].Mesh.SurfaceVertexCount == 3)
assert(Groups[3].Mesh.WaterTriangleCount == 1 and MaterialRules.Materials.Water == "SmoothPlastic")
local Recolored = table.clone(Mesh)
Recolored.Colors, Recolored.FaceColors = table.create(12, 1), table.create(4, 1)
local RecoloredGroups = MaterialGroups.Partition(Recolored, function() end)
for Index, Group in Groups do
	assert(Group.Options.SurfaceType == RecoloredGroups[Index].Options.SurfaceType)
	assert(Group.Options.Material == RecoloredGroups[Index].Options.Material)
	assert(#Group.Mesh.Indices == #RecoloredGroups[Index].Mesh.Indices)
end
local Invalid = table.clone(Mesh)
Invalid.FaceSurfaces = nil
assert(not pcall(MaterialGroups.Partition, Invalid, function() end))
Invalid.FaceSurfaces = {"Grass", "Bogus", "Water", "Rock"}
assert(not pcall(MaterialGroups.Partition, Invalid, function() end))
print("PASS deterministic grouping compacts referenced vertices, preserves face counts and does not classify from colors")

for _, Steepness in {1, 2} do
	for _, FlatShading in {false, true} do
		local Single, SingleMetrics, Baseline = Build("Single", Steepness, FlatShading)
		assert(Single.ClassName == "MeshPart" and SingleMetrics.MeshParts == 1 and SingleMetrics.VisualParts == 1)
		assert(SingleMetrics.CollisionParts == 1 and SingleMetrics.VisualMilliseconds == 0)
		local Grouped, Metrics, Rendered = Build("Grouped", Steepness, FlatShading)
		assert(Grouped.ClassName == "Model" and Grouped.Parent == nil)
		assert(Metrics.MeshParts == 4 and Metrics.VisualParts == 3 and Metrics.CollisionParts == 1)
		assert(Metrics.VisualTriangles == 4 and Metrics.CollisionTriangles == 4)
		assert(Metrics.GrassParts == 1 and Metrics.RockParts == 1 and Metrics.WaterParts == 1 and Metrics.SandParts == 0)
		assert(Grouped.Attributes.SurfaceTriangles == 3 and Grouped.Attributes.WaterTriangles == 1)
		assert(Faces(Baseline.Parts) == Faces(Rendered.Parts), "Material partition moved or recolored a triangle")
		local Collider = Rendered.Parts[1]
		assert(Collider.Parent == Grouped and Collider.Transparency == 1 and not Collider.CastShadow)
		assert(Collider.Anchored and Collider.CanCollide and Collider.CanQuery and not Collider.CanTouch)
		assert(Collider.Options.CollisionFidelity == Single.Options.CollisionFidelity)
		assert(Collider.Material == Roblox.Enum.Material.SmoothPlastic)
		assert(Collider.Editable.ShadeCalls == 0, "Invisible collider should use default mesh attributes")
		assert(Collider.Size == Single.Size and Collider.CFrame == Single.CFrame)
		for Index, Position in Single.Editable.Positions do assert(Collider.Editable.Positions[Index] == Position) end
		for Index, Face in Single.Editable.Faces do
			for Corner = 1, 3 do assert(Collider.Editable.Faces[Index].Vertices[Corner] == Face.Vertices[Corner]) end
		end
		for Index = 2, #Rendered.Parts do
			local Part = Rendered.Parts[Index]
			assert(Part.Parent == Grouped and Part.Anchored and not Part.CanCollide and not Part.CanQuery and not Part.CanTouch)
			assert(Part.Options.CollisionFidelity == Roblox.Enum.CollisionFidelity.Box)
			assert(Part.Material == Roblox.Enum.Material[MaterialRules.Materials[Part.Attributes.SurfaceType]])
			if Part.Name == "Water" then assert(Part.Size.Y > 0 and Part.Editable:GetSize().Y == 0) end
			for _, Face in Part.Editable.Faces do
				for _, Normal in Face.Normals do
					assert(Part.Editable.Normals[Normal].Automatic == (FlatShading or Part.Name == "Water"))
				end
			end
		end
		Grouped:Destroy()
		for _, Part in Rendered.Parts do assert(Part.Destroyed) end
	end
end
print("PASS grouped faces retain world positions/colors at 1x/2x with hard/smooth normals and off-center flat water")
print("PASS original collider stays unchanged, visual boxes cannot collide/query, and chunk destruction owns every part")

local OriginalSurfaces = Mesh.FaceSurfaces
Mesh.FaceSurfaces = {"Snow", "Sand", "Water", "Rock"}
local _, Expanded, ExpandedControl = Build("Grouped")
assert(Expanded.MeshParts == 5 and Expanded.SnowParts == 1 and Expanded.SandParts == 1)
for _, Part in ExpandedControl.Parts do
	if Part.Name == "Snow" then assert(Part.Material == Roblox.Enum.Material.Snow) end
	if Part.Name == "Sand" then assert(Part.Material == Roblox.Enum.Material.Sand) end
end
Mesh.FaceSurfaces = OriginalSurfaces
local OriginalFaceColors = Mesh.FaceColors
Mesh.FaceColors = {0, 0, 1, 0}
local _, _, RecoloredControl = Build("Grouped", 1, false)
for _, Part in RecoloredControl.Parts do
	if Part.Name == "Water" then
		for _, Face in Part.Editable.Faces do
			for _, Normal in Face.Normals do assert(Part.Editable.Normals[Normal].Automatic) end
		end
	end
end
Mesh.FaceColors = OriginalFaceColors
print("PASS snow/sand mappings work and water shading uses semantic tags rather than its display color")

for _, Mode in {"Single", "Grouped"} do
	for FailAt = 1, if Mode == "Single" then 1 else 4 do
		for _, Failure in {"Allocate", "Bake", "MeshPart"} do
			Reset({Fail = Failure, FailAt = FailAt})
			assert(not pcall(ChunkBuilder.Build, Mesh, Settings(Mode), Checkpoint))
			for _, Editable in Control.Editables do assert(Editable.Destroyed) end
			for _, Object in Control.Objects do assert(Object.Destroyed, Failure .. " leaked " .. Object.ClassName) end
		end
		Reset({CancelAfterPart = FailAt})
		assert(not pcall(ChunkBuilder.Build, Mesh, Settings(Mode), Checkpoint))
		for _, Editable in Control.Editables do assert(Editable.Destroyed) end
		for _, Object in Control.Objects do assert(Object.Destroyed, "Cancellation leaked " .. Object.ClassName) end
	end
	local _, _, Complete = Build(Mode)
	for _, CancelAt in {1, Complete.Checkpoints} do
		Reset({CancelAt = CancelAt})
		assert(not pcall(ChunkBuilder.Build, Mesh, Settings(Mode), Checkpoint))
		for _, Object in Control.Objects do assert(Object.Destroyed) end
	end
end
print("PASS allocation/baking/part failures and early/late cancellation release all pending chunk resources")

local _, Sample = Build("Grouped")
local Totals = RenderMetrics.New()
RenderMetrics.Add(Totals, Sample)
RenderMetrics.Add(Totals, Sample)
assert(Totals.Chunks == 2 and Totals.MeshParts == 8 and Totals.VisualParts == 6 and Totals.CollisionParts == 2)
local Attributes = {}
local Status = {SetAttribute = function(_, Name, Value) Attributes[Name] = Value end}
RenderMetrics.Publish(Status, Totals)
assert(Attributes.RenderMeshParts == 8 and Attributes.RenderGrassParts == 2)
for _, Line in string.split(RenderMetrics.Format(Totals, "Grouped"), "\n") do assert(#Line <= 80, Line) end
RenderMetrics.Publish(Status, RenderMetrics.New())
assert(Attributes.RenderMeshParts == 0 and Attributes.RenderGrassParts == 0 and Attributes.RenderChunks == 0)
print("PASS render counters aggregate actual parts/triangles, fit the console, and reset per generation")

Mesh.FaceRgb = {0x228833, 0xBB4433, 0x196EA8, 0xBB4433}
Mesh.FaceLandCover = {30, 60, 80, 0}
local _, _, ColoredSingle = Build("Single")
local _, ColoredMetrics, ColoredGrouped = Build("Grouped")
assert(Faces(ColoredSingle.Parts) == Faces(ColoredGrouped.Parts))
assert(ColoredMetrics.MeshParts == 4 and ColoredMetrics.RockParts == 1)
for _, Part in ColoredGrouped.Parts do
	if Part.Name == "Collision" then continue end
	for _, Face in Part.Editable.Faces do
		assert(Face.Colors[1] == Face.Colors[2] and Face.Colors[2] == Face.Colors[3], "Color is not flat per triangle")
	end
	if Part.Name == "Rock" then
		assert(Part.Material == Roblox.Enum.Material.Rock)
		local Rgb = Part.Editable.Colors[Part.Editable.Faces[1].Colors[1]]
		assert(math.abs(Rgb.R - 187 / 255) < 0.00001 and math.abs(Rgb.G - 68 / 255) < 0.00001)
	end
	if Part.Name == "Water" then
		local Face = Part.Editable.Faces[1]
		local Rgb = Part.Editable.Colors[Face.Colors[1]]
		assert(math.abs(Rgb.R - 25 / 255) < 0.00001
			and math.abs(Rgb.G - 110 / 255) < 0.00001
			and math.abs(Rgb.B - 168 / 255) < 0.00001, "Water imagery was replaced by the palette")
		assert(not Part.CanCollide and not Part.CanQuery)
		for _, Normal in Face.Normals do assert(Part.Editable.Normals[Normal].Automatic) end
	end
end
Mesh.FaceRgb, Mesh.FaceLandCover = nil, nil
print("PASS flat RGB survives Single/Grouped, deduplicates color attributes and never splits parts by color")
for _, Group in MaterialGroups.Partition(Mesh, function() end) do
	if Group.Options.SurfaceType == "Water" then Mesh.StreamMesh = Group.Mesh end
end
assert(Mesh.StreamMesh)
for _, Mode in {"Single", "Grouped"} do
	local _, StreamMetrics, StreamControl = Build(Mode)
	assert(StreamMetrics.StreamParts == 1 and StreamMetrics.StreamTriangles == Mesh.StreamMesh.SurfaceTriangleCount)
	assert(StreamMetrics.CollisionTriangles == #Mesh.Indices / 3)
	assert(StreamMetrics.VisualTriangles == #Mesh.Indices / 3 + Mesh.StreamMesh.SurfaceTriangleCount)
	local Found = false
	for _, Part in StreamControl.Parts do
		if Part.Name == "Streams" then
			Found = true
			assert(not Part.CanCollide and not Part.CanQuery and not Part.CanTouch and not Part.CastShadow)
		end
	end
	assert(Found)
	Reset({Fail = "Bake", FailAt = if Mode == "Single" then 2 else 5})
	assert(not pcall(ChunkBuilder.Build, Mesh, Settings(Mode), Checkpoint))
	for _, Editable in Control.Editables do assert(Editable.Destroyed) end
	for _, Object in Control.Objects do assert(Object.Destroyed, "Stream failure leaked a resource") end
end
local Dense = table.clone(Mesh.StreamMesh)
Dense.Indices, Dense.FaceSurfaces, Dense.FaceColors, Dense.FaceRgb = {}, {}, {}, {}
for Face = 1, 16385 do
 for Corner = 1, 3 do table.insert(Dense.Indices, Mesh.StreamMesh.Indices[Corner]) end
 table.insert(Dense.FaceSurfaces, "Water"); table.insert(Dense.FaceColors, 4); table.insert(Dense.FaceRgb, 0x39788C)
end
Dense.SurfaceTriangleCount, Dense.WaterTriangleCount = 16385, 16385
Mesh.StreamMesh = Dense
local _, DenseMetrics, DenseControl = Build("Grouped")
assert(DenseMetrics.VisualRemovedAttributes == 0 and DenseMetrics.VisualCompactMilliseconds == 0)
assert(DenseMetrics.StreamParts == 2 and DenseMetrics.StreamTriangles == 16385)
local DenseFaces = 0
for _, Part in DenseControl.Parts do
 if Part.Name == "Streams" then
  assert(#Part.Editable.Faces <= 16384 and #Part.Editable.Positions == 3, "Repeated water vertices should be reused")
  DenseFaces += #Part.Editable.Faces
 end
end
assert(DenseFaces == 16385)
Reset({Clock=0})
local _, TimedMetrics=ChunkBuilder.Build(Mesh,Settings("Grouped"),Checkpoint)
assert(math.abs(TimedMetrics.StreamBakeMilliseconds-14)<1e-7)
assert(math.abs(TimedMetrics.StreamMeshPartMilliseconds-22)<1e-7)
assert(TimedMetrics.StreamCompactMilliseconds==0 and TimedMetrics.VisualRemovedAttributes==0)
assert(TimedMetrics.StreamUploadMilliseconds==0)
print("PASS stream engine timings isolate bake/part and sum both partitions; cleanup disabled")
Reset({Fail = "Bake", FailAt = 6})
assert(not pcall(ChunkBuilder.Build, Mesh, Settings("Grouped"), Checkpoint))
for _, Editable in Control.Editables do assert(Editable.Destroyed) end
for _, Object in Control.Objects do assert(Object.Destroyed, "Second stream partition failure leaked resources") end
print("PASS dense streams split within engine limits, count every face and clean up a failed second mesh")
Mesh.StreamMesh = nil
print("PASS Single/Grouped stream visuals retain terrain collision, count extra faces and clean up failed baking")


local Process, Serde = require("@lune/process"), require("@lune/serde")
if Process.args[1] and Process.args[2] then
 local Root = Process.args[1]
 local Manifest = Serde.decode("json", FileSystem.readFile(Root.."/manifest.json"))
 local BuilderPath, ChunkPath = "ServerScriptService/EarthServer/MeshBuilder.luau", "ServerScriptService/EarthServer/ChunkBuilder.luau"
 local Optimized = ChunkBuilder
 Sources[BuilderPath], Modules[BuilderPath], Modules[ChunkPath] = FileSystem.readFile(Process.args[2]), nil, nil
 local Legacy = Load(ChunkPath)
 local Options, Water, Mesher, Streams = Presets.GetStartup(), Load("ReplicatedStorage/EarthShared/WaterData.luau"),
  Load("ReplicatedStorage/EarthShared/TerrainMesher.luau"), Load("ReplicatedStorage/EarthShared/StreamData.luau")
 local Layer = Load("ServerStorage/EarthData/AlpsStreams20km.luau")
 local NodeColors = table.create(#Layer.Nodes, 0x39788C)
 local Tiles, OldVertices, NewVertices, OldShade, NewShade, OldAttributes, NewAttributes = TileMath.Plan(Options), 0,0,0,0,0,0
 local function Render(Builder, Data)
  Reset()
  local _, Metrics = Builder.Build(Data, Options, Checkpoint)
  local Vertices, Shade, Attributes = 0,0,0
  for _, E in Control.Editables do
   assert(E.Destroyed); Vertices+=#E.Positions; Shade+=E.ShadeCalls
   for _ in E.Colors do Attributes+=1 end
   for _ in E.Normals do Attributes+=1 end
  end
  return Control.Parts, Metrics, Vertices, Shade, Attributes
 end
 for _, Pair in {{0,0},{-1,0},{1,1},{-4,-7},{4,-7},{-7,-4}} do
  local Tile
  for _, T in Tiles do if T.Column==Pair[1] and T.Row==Pair[2] then Tile=T end end
  local Pack = Serde.decode("json",FileSystem.readFile(Root..string.format("/pack-%d-%d.json",math.floor(Pair[1]/2),math.floor(Pair[2]/2))))
  local Grid
  for _, Entry in Pack.Tiles do if Entry.Column==Pair[1] and Entry.Row==Pair[2] then Grid=Entry.Grid end end
  local Data = Mesher.Build({Tile=Tile,Grid=Grid,Water=Water.ForTile(Manifest.Water,Tile,Options.ShorelineBlendMeters),
   Streams=Streams.ForTile(Layer,Tile,NodeColors)},Options,function() end)
  local OldParts, OldMetrics, OV, OS, OA = Render(Legacy,Data)
  local NewParts, NewMetrics, NV, NS, NA = Render(Optimized,Data)
  assert(Faces(OldParts)==Faces(NewParts), "Optimized build changed visible triangle coordinates/colors")
  for _, Key in {"MeshParts","VisualParts","CollisionParts","VisualTriangles","CollisionTriangles","StreamTriangles","StreamParts"} do
   assert(OldMetrics[Key]==NewMetrics[Key], Key)
  end
  local A,B=OldParts[1],NewParts[1]
  assert(A.Size==B.Size and A.CFrame==B.CFrame and A.Options.CollisionFidelity==B.Options.CollisionFidelity)
  for Index,P in A.Editable.Positions do assert(P==B.Editable.Positions[Index]) end
  for Index,F in A.Editable.Faces do for Corner=1,3 do assert(F.Vertices[Corner]==B.Editable.Faces[Index].Vertices[Corner]) end end
  OldVertices+=OV;NewVertices+=NV;OldShade+=OS;NewShade+=NS
  OldAttributes+=OA;NewAttributes+=NA
 end
 assert(NewVertices <= OldVertices and NewShade <= OldShade and NewAttributes <= OldAttributes)
 print(string.format("PASS six real tiles: exact visual/collision geometry/colors and metrics; AddVertex %d -> %d; shading calls %d -> %d (mock API counts, not Roblox time)",OldVertices,NewVertices,OldShade,NewShade))
 print(string.format("PASS cleanup-disabled benchmark: %d -> %d retained color/normal IDs (mock counts, not Roblox time)",OldAttributes,NewAttributes))
end
