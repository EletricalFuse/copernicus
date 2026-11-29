--!strict

local FileSystem = require("@lune/fs")
local Luau = require("@lune/luau")

local Modules = {}
local function Node(Path)
	return setmetatable({Path = Path}, {
		__index = function(_, Name)
			if Name == "Parent" then return Node(string.match(Path, "^(.*)/[^/]+$") or "") end
			return Node(Path .. "/" .. Name)
		end,
	})
end

local Load
Load = function(Reference)
	local Path = if type(Reference) == "string" then Reference else Reference.Path .. ".luau"
	if Modules[Path] then return Modules[Path] end
	Modules[Path] = Luau.load(FileSystem.readFile(Path), {
		debugName   = Path,
		environment = {script = Node(string.gsub(Path, "%.luau$", "")), require = Load},
	})()
	return Modules[Path]
end

local Config = Load("ReplicatedStorage/EarthShared/Config.luau")
local TileMath = Load("ReplicatedStorage/EarthShared/TileMath.luau")
local Geometry = Load("ReplicatedStorage/EarthShared/PlanarGeometry.luau")
local Sampler = Load("ReplicatedStorage/EarthShared/PointSampler.luau")
local Heights = Load("ReplicatedStorage/EarthShared/HeightSampler.luau")
local Triangulator = Load("ReplicatedStorage/EarthShared/ConstrainedTriangulator.luau")
local Mesher = Load("ReplicatedStorage/EarthShared/TerrainMesher.luau")
local Geo = Load("ReplicatedStorage/EarthShared/Geo.luau")
local Grid = Load("ServerStorage/EarthData/Rainier.luau")
local Settings = Config.Resolve({Mesher = "Irregular", SampleSpacingMeters = 60})
local Tiles = TileMath.Plan(Settings)
local Data = {Tile = Tiles[1], Grid = Grid}
local function Checkpoint() end

local function Equal(First, Second)
	if type(First) ~= "table" then return First == Second end
	if type(Second) ~= "table" then return false end
	for Key, Value in First do if not Equal(Value, Second[Key]) then return false end end
	for Key in Second do if First[Key] == nil then return false end end
	return true
end

for _, Overrides in {
	{Mesher = "Unknown"}, {TerrainSeed = -1}, {TerrainSeed = 0.5}, {TerrainSeed = 2147483647},
	{Mesher = "Irregular", ChunkSizeMeters = 1920, SampleSpacingMeters = 30},
	{ElevationExaggeration = 0}, {ElevationExaggeration = math.huge},
} do
	assert(not pcall(Config.Resolve, Overrides))
end
print("PASS mesher, seed, density, and exaggeration validation")

local Points, Perimeter = Sampler.Generate(Data, Settings, Checkpoint)
assert(#Points == 289 and #Perimeter == 64)
local OffGrid = 0
for Index, Point in Points do
	assert(Point.X % 1 == 0 and Point.Z % 1 == 0)
	if Point.X % Geometry.UnitsPerSample ~= 0 or Point.Z % Geometry.UnitsPerSample ~= 0 then OffGrid += 1 end
	for OtherIndex = Index + 1, #Points do
		local Other = Points[OtherIndex]
		local DistanceSquared = (Other.X - Point.X) ^ 2 + (Other.Z - Point.Z) ^ 2
		assert(DistanceSquared >= (Sampler.MinimumSeparation * Geometry.UnitsPerSample) ^ 2)
	end
end
assert(OffGrid > 200, "Interior samples still follow a regular lattice at DEM spacing")
assert(Equal(Points, Sampler.Generate(Data, Settings, Checkpoint)))
local AnotherGrid = table.clone(Grid)
AnotherGrid.Id = "different-snapshot"
assert(Equal(Points, Sampler.Generate({Tile = Data.Tile, Grid = AnotherGrid}, Settings, Checkpoint)))
local ChangedSeed = Config.Resolve({Mesher = "Irregular", SampleSpacingMeters = 60, TerrainSeed = 2})
assert(not Equal(Points, Sampler.Generate(Data, ChangedSeed, Checkpoint)))
print("PASS deterministic well-spaced points independent of snapshot identity")

local Indices = Triangulator.Build(Points, 16, Checkpoint)
assert(#Indices == 512 * 3)
local Area = 0
for Offset = 1, #Indices, 3 do
	local First, Second, Third = Points[Indices[Offset]], Points[Indices[Offset + 2]], Points[Indices[Offset + 1]]
	local FaceArea = Geometry.Orient(First, Second, Third)
	assert(FaceArea > 0)
	Area += FaceArea
	for _, Point in Points do
		assert(Geometry.InCircle(First, Second, Third, Point) <= 0, "Non-Delaunay interior triangulation")
	end
end
assert(Area == 2 * (16 * Geometry.UnitsPerSample) ^ 2)
assert(Equal(Indices, Triangulator.Build(Points, 16, Checkpoint)))
print("PASS Delaunay condition, full area coverage, winding, and deterministic topology")

local Meshes = {}
for _, Tile in Tiles do
	local Mesh = Mesher.Build({Tile = Tile, Grid = Grid}, Settings, Checkpoint)
	Meshes[Tile.Id] = Mesh
	assert(Mesh.SurfaceVertexCount == 289 and Mesh.SurfaceTriangleCount == 512 and #Mesh.Indices / 3 == 642)
	for Index = 1, Mesh.SurfaceVertexCount do
		local Point = Mesh.Positions[Index]
		assert(Point.Y == Heights.Sample(Grid, Tile.MinX + Point.X, Tile.MinZ + Point.Z))
	end
end

local Left, Right = Meshes["-1:-1@960"], Meshes["0:-1@960"]
local North, South = Meshes["-1:-1@960"], Meshes["-1:0@960"]
local function CompareEdge(FirstMesh, SecondMesh, Axis)
	local Edge = {}
	local Along = if Axis == "X" then "Z" else "X"
	for Index = 1, FirstMesh.SurfaceVertexCount do
		local Point = FirstMesh.Positions[Index]
		if Point[Axis] == 960 then Edge[Point[Along]] = Index end
	end
	local Matched = 0
	for Index = 1, SecondMesh.SurfaceVertexCount do
		local Point = SecondMesh.Positions[Index]
		if Point[Axis] == 0 then
			local FirstIndex = Edge[Point[Along]]
			assert(FirstIndex and FirstMesh.Positions[FirstIndex].Y == Point.Y)
			assert(Equal(FirstMesh.Normals[FirstIndex], SecondMesh.Normals[Index]))
			for _, Exaggeration in {0.5, 1, 1.5, 2} do
				local Transform = Config.Resolve({StudsPerMeter = 0.2, ElevationExaggeration = Exaggeration})
				local FirstPoint = FirstMesh.Positions[FirstIndex]
				local FirstWorld = Geo.ToStuds({X = FirstMesh.Tile.MinX + FirstPoint.X, Y = FirstPoint.Y,
					Z = FirstMesh.Tile.MinZ + FirstPoint.Z}, Transform)
				local SecondWorld = Geo.ToStuds({X = SecondMesh.Tile.MinX + Point.X, Y = Point.Y,
					Z = SecondMesh.Tile.MinZ + Point.Z}, Transform)
				assert(Equal(FirstWorld, SecondWorld))
			end
			Matched += 1
		end
	end
	assert(Matched == 17)
end
CompareEdge(Left, Right, "X")
CompareEdge(North, South, "Z")
print("PASS DEM sampling, unchanged triangle counts, and seamless borders at multiple steepness settings")

local Key = TileMath.CacheKey(Grid.Id, Data.Tile, Settings)
assert(Key ~= TileMath.CacheKey(Grid.Id, Data.Tile, ChangedSeed))
assert(Key ~= TileMath.CacheKey(Grid.Id, Data.Tile, Config.Resolve({SampleSpacingMeters = 60})))
local Transformed = Config.Resolve({Mesher = "Irregular", SampleSpacingMeters = 60, StudsPerMeter = 0.2,
	ElevationExaggeration = 1.5, FlatShading = false})
assert(Key == TileMath.CacheKey(Grid.Id, Data.Tile, Transformed))
assert(Equal(Mesher.Build(Data, Settings, Checkpoint), Mesher.Build(Data, Transformed, Checkpoint)))
print("PASS cache isolation and scale-independent raw geometry")

local Calls = 0
assert(not pcall(Sampler.Generate, Data, Settings, function()
	Calls += 1
	if Calls == 3 then error("cancelled") end
end))
Calls = 0
assert(not pcall(Triangulator.Build, Points, 16, function()
	Calls += 1
	if Calls == 3 then error("cancelled") end
end))
local Broken = table.clone(Points)
Broken[#Broken] = Broken[1]
assert(not pcall(Triangulator.Build, Broken, 16, Checkpoint))
Broken[#Broken] = {X = 0.5, Z = 40}
assert(not pcall(Triangulator.Build, Broken, 16, Checkpoint))
print("PASS cancellation and invalid-coordinate rejection")

local Started = os.clock()
local Cases = 0
for _, Segments in {1, 2, 3, 4, 8, 16, 32} do
	for _, Seed in {0, 1, 73, 2147483646} do
		local Options = Config.Resolve({Mesher = "Irregular", SampleSpacingMeters = 30,
			ChunkSizeMeters = Segments * 30, TerrainSeed = Seed})
		local Tile = {Id = "stress", Column = -11, Row = 7, MinX = -11 * Options.ChunkSizeMeters,
			MinZ = 7 * Options.ChunkSizeMeters, Size = Options.ChunkSizeMeters}
		local Samples = Sampler.Generate({Tile = Tile, Grid = Grid}, Options, Checkpoint)
		local Faces = Triangulator.Build(Samples, Segments, Checkpoint)
		assert(#Faces / 3 == 2 * Segments * Segments)
		Cases += 1
	end
end
print(string.format("PASS %d bounded topology cases across seeds and densities in %.2fs", Cases, os.clock() - Started))

for Seed = 1, 48 do
	local Options = Config.Resolve({Mesher = "Irregular", SampleSpacingMeters = 60, TerrainSeed = Seed})
	local Tile = {Id = "seed-stress", Column = Seed % 22 - 11, Row = math.floor(Seed / 3) - 8,
		MinX = 0, MinZ = 0, Size = 960}
	local Samples = Sampler.Generate({Tile = Tile, Grid = Grid}, Options, Checkpoint)
	local Faces = Triangulator.Build(Samples, 16, Checkpoint)
	assert(#Faces / 3 == 512)
end
print("PASS 48 additional seed/tile-coordinate combinations")
