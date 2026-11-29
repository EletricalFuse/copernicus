--!strict

local FileSystem = require("@lune/fs")
local Luau = require("@lune/luau")
local Process = require("@lune/process")
local Serde = require("@lune/serde")

local function Node(Path)
	return setmetatable({Path = Path}, {__index = function(_, Name)
		return Node(if Name == "Parent" then string.match(Path, "^(.*)/[^/]+$") or "" else Path .. "/" .. Name)
	end})
end

local function Context(Legacy, Instrument)
	local Modules = {}
	local Counts = {Circle = 0, Orient = 0}
	local Load
	Load = function(Reference)
		local Path = if type(Reference) == "string" then Reference else Reference.Path .. ".luau"
		if Modules[Path] then return Modules[Path] end
		local Source = if Legacy and Path == "ReplicatedStorage/EarthShared/ConstrainedTriangulator.luau"
			then "tests/luau/fixtures/ConstrainedTriangulatorLegacy.luau" else Path
		local Module = Luau.load(FileSystem.readFile(Source), {
			debugName   = Source,
			environment = {script = Node(string.gsub(Path, "%.luau$", "")), require = Load},
		})()
		if Instrument and Path == "ReplicatedStorage/EarthShared/PlanarGeometry.luau" then
			local Geometry = Module
			Module = table.clone(Geometry)
			Module.InCircle = function(...)
				Counts.Circle += 1
				return Geometry.InCircle(...)
			end
			Module.Orient = function(...)
				Counts.Orient += 1
				return Geometry.Orient(...)
			end
		end
		Modules[Path] = Module
		return Module
	end
	return Load, Counts
end

local Load = Context(false)
local LoadLegacy = Context(true)
local Triangulator = Load("ReplicatedStorage/EarthShared/ConstrainedTriangulator.luau")
local Legacy = LoadLegacy("ReplicatedStorage/EarthShared/ConstrainedTriangulator.luau")
local Geometry = Load("ReplicatedStorage/EarthShared/PlanarGeometry.luau")
local Sampler = Load("ReplicatedStorage/EarthShared/PointSampler.luau")
local Presets = Load("ReplicatedStorage/EarthShared/TestPresets.luau")
local TileMath = Load("ReplicatedStorage/EarthShared/TileMath.luau")
local function Checkpoint() end

local function Equal(First, Second)
	if type(First) ~= "table" then return First == Second end
	if type(Second) ~= "table" then return false end
	for Key, Value in First do if not Equal(Value, Second[Key]) then return false end end
	for Key in Second do if First[Key] == nil then return false end end
	return true
end

local function Samples(Segments, Seed, Column, Row)
	return Sampler.Generate({
		Grid = {Latitude = 46.498, Longitude = 7.727},
		Tile = {Column = Column, Row = Row, Size = 1920},
	}, {TerrainSeed = Seed, SampleSpacingMeters = 1920 / Segments}, Checkpoint)
end

local Cases = 0
local function Compare(Points, Segments)
	local Expected = Legacy.Build(Points, Segments, Checkpoint)
	local Actual = Triangulator.Build(Points, Segments, Checkpoint)
	assert(Equal(Expected, Actual), "Triangle indices/order changed at " .. Segments .. " segments, case " .. Cases)
	assert(#Actual == 6 * Segments * Segments)
	Cases += 1
	return Actual
end

for _, Segments in {1, 2, 3, 4, 8, 16, 32} do
	for _, Seed in {0, 1, 73, 2147483646} do
		Compare(Samples(Segments, Seed, -11, 7), Segments)
	end
end
for Seed = 1, 48 do
	Compare(Samples(if Seed % 3 == 0 then 32 else 16, Seed, Seed % 22 - 11, math.floor(Seed / 3) - 8),
		if Seed % 3 == 0 then 32 else 16)
end
print(string.format("PASS %d differential seed/density/coordinate cases preserve every legacy triangle index and its order", Cases))

for _, Segments in {2, 4, 8, 16, 32} do
	local Original = Samples(Segments, 1, 0, 0)
	local Points = {}
	for Index = 1, Segments * 4 + 1 do Points[Index] = Original[Index] end
	for Row = 1, Segments - 1 do
		for Column = 1, Segments - 1 do
			if Column ~= Segments / 2 or Row ~= Segments / 2 then
				table.insert(Points, {X = Column * Geometry.UnitsPerSample, Z = Row * Geometry.UnitsPerSample})
			end
		end
	end
	Compare(Points, Segments)
	local Reversed = table.clone(Points)
	for Index = Segments * 4 + 2, #Points do
		Reversed[Index] = Points[#Points - Index + Segments * 4 + 2]
	end
	Compare(Reversed, Segments)
	local Clustered = table.clone(Points)
	for Index = Segments * 4 + 2, #Clustered do
		local Offset = Index - Segments * 4 - 2
		Clustered[Index] = {X = 1 + Offset % Segments, Z = 1 + math.floor(Offset / Segments)}
	end
	Compare(Clustered, Segments)
end
print("PASS cocircular lattice ties, edge insertions, reversed ordering and clustered interior points match legacy output")

local MeasuredLoad, Counts = Context(false, true)
local MeasuredLegacyLoad, LegacyCounts = Context(true, true)
local Measured = MeasuredLoad("ReplicatedStorage/EarthShared/ConstrainedTriangulator.luau")
local MeasuredLegacy = MeasuredLegacyLoad("ReplicatedStorage/EarthShared/ConstrainedTriangulator.luau")
local Options = Presets.GetMaterials("Grouped", 60)
local Tiles = TileMath.Plan(Options)
local OptimizedTime, LegacyTime = 0, 0
local OptimizedChecks, LegacyChecks = 0, 0
for _, Tile in Tiles do
	local Points = Samples(32, 1, Tile.Column, Tile.Row)
	local Started = os.clock()
	local Expected = Legacy.Build(Points, 32, Checkpoint)
	LegacyTime += os.clock() - Started
	Started = os.clock()
	local Actual = Triangulator.Build(Points, 32, Checkpoint)
	OptimizedTime += os.clock() - Started
	assert(Equal(Expected, Actual))
	MeasuredLegacy.Build(Points, 32, function() LegacyChecks += 1 end)
	Measured.Build(Points, 32, function() OptimizedChecks += 1 end)
end
assert(Counts.Circle < LegacyCounts.Circle / 5, "Fine triangulation still tests too many circumcircles")
assert(Counts.Circle + Counts.Orient < (LegacyCounts.Circle + LegacyCounts.Orient) / 4,
	"Point location replaced the old scan with too many orientation tests")
print(string.format("PASS 12-tile 60 m differential benchmark: InCircle %d -> %d; Orient %d -> %d; checkpoints %d -> %d",
	LegacyCounts.Circle, Counts.Circle, LegacyCounts.Orient, Counts.Orient, LegacyChecks, OptimizedChecks))
print(string.format("Local no-yield triangulation wall time (not Roblox): legacy %.1fms; indexed %.1fms; %.2fx",
	LegacyTime * 1000, OptimizedTime * 1000, LegacyTime / OptimizedTime))

local Points = Samples(32, 7, -2, 1)
local Calls = 0
local Expected = Triangulator.Build(Points, 32, function() Calls += 1 end)
for _, StopAt in {1, 10, math.floor(Calls / 2), Calls - 1} do
	local Completed = 0
	local Success, Failure = pcall(Triangulator.Build, Points, 32, function()
		Completed += 1
		if Completed == StopAt then error("cancel-optimization-test", 0) end
	end)
	assert(not Success and tostring(Failure) == "cancel-optimization-test" and Completed == StopAt)
	assert(Equal(Expected, Triangulator.Build(Points, 32, Checkpoint)))
end
local OtherPoints = Samples(16, 73, 1, -2)
local First = coroutine.create(function() return Triangulator.Build(Points, 32, function() coroutine.yield() end) end)
local Second = coroutine.create(function() return Triangulator.Build(OtherPoints, 16, function() coroutine.yield() end) end)
local Results = {}
while coroutine.status(First) ~= "dead" or coroutine.status(Second) ~= "dead" do
	for _, Thread in {First, Second} do
		if coroutine.status(Thread) == "dead" then continue end
		local Success, Result = coroutine.resume(Thread)
		assert(Success, tostring(Result))
		if coroutine.status(Thread) == "dead" then Results[Thread] = Result end
	end
end
assert(Equal(Results[First], Expected))
assert(Equal(Results[Second], Legacy.Build(OtherPoints, 16, Checkpoint)))
print("PASS cancellation discards partial indexes and interleaved chunk jobs never share triangulation state")

local Mesher = Load("ReplicatedStorage/EarthShared/TerrainMesher.luau")
local LegacyMesher = LoadLegacy("ReplicatedStorage/EarthShared/TerrainMesher.luau")
local WaterData = Load("ReplicatedStorage/EarthShared/WaterData.luau")
local Water = {Bodies = {{Height = 1500, Triangles = {
	{-555, 55, 777, 377, 93, 1555}, {-555, 55, 93, 1555, -1300, 911},
}}}}
for _, Spacing in {60, 120, 240} do
	local Settings = Presets.GetMaterials("Grouped", Spacing)
	local SourceSpacing = math.min(Spacing, 120)
	local Width = 1920 / SourceSpacing + 3
	for _, Column in {-1, 0} do
		local Tile = {Id = Column .. ":0@1920", Column = Column, Row = 0, MinX = Column * 1920, MinZ = 0, Size = 1920}
		local Grid = {Id = "synthetic", Latitude = 46.498, Longitude = 7.727,
			MinX = Tile.MinX - SourceSpacing, MinZ = -SourceSpacing, Spacing = SourceSpacing,
			Width = Width, Height = Width, Heights = {}}
		for Row = 0, Width - 1 do
			for SampleColumn = 0, Width - 1 do
				table.insert(Grid.Heights, 1500 + (Grid.MinX + SampleColumn * SourceSpacing) * 0.002
					+ (Grid.MinZ + Row * SourceSpacing) * 0.003)
			end
		end
		for _, Wet in {false, true} do
			local Data = {Grid = Grid, Tile = Tile, Water = if Wet then WaterData.ForTile(Water, Tile, 120) else nil}
			assert(Equal(LegacyMesher.Build(Data, Settings, Checkpoint), Mesher.Build(Data, Settings, Checkpoint)),
				"Closed mesh, water refinement, normals or material classification changed")
		end
	end
end
print("PASS Low/Default/High complete dry/lake meshes retain positions, normals, indices, colors, materials and closed collision geometry")

if Process.args[1] then
	local Payload = string.gsub(FileSystem.readFile(Process.args[1]), "^\239\187\191", "")
	local Bundle = Serde.decode("json", Payload)
	local Settings = Presets.GetMaterials("Grouped", Bundle.Manifest.Spacing)
	WaterData.Validate(Bundle.Manifest, "Lakes")
	local Chunks, SurfaceTriangles, WaterTriangles = 0, 0, 0
	for _, Pack in Bundle.Packs do
		for _, Entry in Pack.Tiles do
			local Tile = {Id = Entry.Column .. ":" .. Entry.Row .. "@1920", Column = Entry.Column, Row = Entry.Row,
				MinX = Entry.Column * 1920, MinZ = Entry.Row * 1920, Size = 1920}
			local Data = {Tile = Tile, Grid = Entry.Grid, Water = WaterData.ForTile(Bundle.Manifest.Water, Tile, 120)}
			local ExpectedMesh = LegacyMesher.Build(Data, Settings, Checkpoint)
			local ActualMesh = Mesher.Build(Data, Settings, Checkpoint)
			assert(Equal(ExpectedMesh, ActualMesh), "Cached lake mesh changed: " .. Tile.Id)
			Chunks += 1
			SurfaceTriangles += ActualMesh.SurfaceTriangleCount
			WaterTriangles += ActualMesh.WaterTriangleCount or 0
		end
	end
	assert(Chunks == Bundle.Manifest.TileCount)
	print(string.format("PASS cached lake snapshot preserves all %d meshes: %d surface / %d blue triangles at %g m",
		Chunks, SurfaceTriangles, WaterTriangles, Bundle.Manifest.Spacing))
end
