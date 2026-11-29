--!strict

local FileSystem = require("@lune/fs")
local Luau = require("@lune/luau")
local Serde = require("@lune/serde")
local Process = require("@lune/process")
local Modules = {}
local function Node(Path)
	return setmetatable({Path = Path}, {__index = function(_, Name)
		return Node(if Name == "Parent" then string.match(Path, "^(.*)/[^/]+$") or "" else Path .. "/" .. Name)
	end})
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
local Presets = Load("ReplicatedStorage/EarthShared/TestPresets.luau")
local Mesher = Load("ReplicatedStorage/EarthShared/TerrainMesher.luau")
local WaterData = Load("ReplicatedStorage/EarthShared/WaterData.luau")
local ShorelineBlend = Load("ReplicatedStorage/EarthShared/ShorelineBlend.luau")
local HeightSampler = Load("ReplicatedStorage/EarthShared/HeightSampler.luau")
local Geometry = Load("ReplicatedStorage/EarthShared/PlanarGeometry.luau")
local TileMath = Load("ReplicatedStorage/EarthShared/TileMath.luau")
local Settings = table.clone(Presets.GetOnDemand("http://127.0.0.1:8793", 46.498, 7.727, 2000))
Settings.WaterMode = "Lakes"
Settings = Config.Resolve(Settings)
local Grid = {
	Id = "synthetic", Latitude = 46.498, Longitude = 7.727, MinX = -3960, MinZ = -3960, Width = 67, Height = 67, Spacing = 120, Heights = {},
}
for Row = 0, 66 do
	for Column = 0, 66 do table.insert(Grid.Heights, 1700 + Row * 0.3 + Column * 0.2) end
end
local function Checkpoint() end
local function Rectangle(MinX, MinZ, MaxX, MaxZ)
	return {{MinX, MinZ, MaxX, MinZ, MaxX, MaxZ}, {MinX, MinZ, MaxX, MaxZ, MinX, MaxZ}}
end
local function Layer(Faces)
	return {Bodies = {{Height = 1705, Triangles = Faces}}}
end
local function Audit(Mesh, Real)
	local Area, WetArea, Edges = 0, 0, {}
	assert(#Mesh.FaceSurfaces == #Mesh.Indices / 3)
	for Offset = 1, Mesh.SurfaceTriangleCount * 3, 3 do
		local First, Second, Third = Mesh.Positions[Mesh.Indices[Offset]], Mesh.Positions[Mesh.Indices[Offset + 1]], Mesh.Positions[Mesh.Indices[Offset + 2]]
		local FaceArea = -Geometry.Orient(First, Second, Third) / 2
		assert(FaceArea > 0, "Degenerate surface")
		Area += FaceArea
		if Mesh.FaceColors and Mesh.FaceColors[(Offset + 2) / 3] == 4 then
			assert(Mesh.FaceSurfaces[(Offset + 2) / 3] == "Water")
			local Height = if Real then First.Y else 1705
			assert(math.abs(First.Y - Height) < 0.00001 and math.abs(Second.Y - Height) < 0.00001 and math.abs(Third.Y - Height) < 0.00001, "Lake is not level")
			WetArea += FaceArea
		else
			assert(Mesh.FaceSurfaces[(Offset + 2) / 3] ~= "Water")
		end
		for Corner = 0, 2 do
			local Start, Finish = Mesh.Indices[Offset + Corner], Mesh.Indices[Offset + (Corner + 1) % 3]
			local Key = math.min(Start, Finish) .. ":" .. math.max(Start, Finish)
			Edges[Key] = Edges[Key] or {Count = 0, Start = Start, Finish = Finish}
			Edges[Key].Count += 1
		end
	end
	assert(math.abs(Area - Mesh.Tile.Size ^ 2) < 0.03, "Surface area mismatch: " .. Area)
	for _, Edge in Edges do
		local First, Second = Mesh.Positions[Edge.Start], Mesh.Positions[Edge.Finish]
		local Boundary = (First.X == Second.X and (First.X == 0 or First.X == Mesh.Tile.Size))
			or (First.Z == Second.Z and (First.Z == 0 or First.Z == Mesh.Tile.Size))
		assert(Edge.Count == (if Boundary then 1 else 2), "Unmatched surface edge: " .. Edge.Start .. ":" .. Edge.Finish
			.. " count " .. Edge.Count .. " " .. Serde.encode("json", First) .. " " .. Serde.encode("json", Second))
	end
	return WetArea
end
local function Build(Tile, Water, Options)
	Options = Options or Settings
	return Mesher.Build({Tile = Tile, Grid = Grid, Water = WaterData.ForTile(Water, Tile, Options.ShorelineBlendMeters)}, Options, Checkpoint)
end
local Tile = {Id = "0:0@1920", MinX = 0, MinZ = 0, Size = 1920, Column = 0, Row = 0}
local RectangleWater = Layer(Rectangle(100, 100, 500, 500))
local Blend = ShorelineBlend.New(WaterData.ForTile(RectangleWater, Tile, 120), 120, Checkpoint)
assert(Blend({X = 100, Z = 300}, 2000) == 1705)
assert(Blend({X = 40, Z = 300}, 2000) == (2000 + 1705) / 2)
assert(Blend({X = -20, Z = 300}, 2000) == 2000)
assert(Blend({X = -100, Z = 300}, 2000) == 2000)
local Previous = 1705
for Distance = 0, 120 do
	local Height = Blend({X = 100 - Distance, Z = 300}, 2000)
	assert(Height >= Previous and Height <= 2000)
	Previous = Height
end
local Disabled = ShorelineBlend.New(WaterData.ForTile(RectangleWater, Tile), 0, Checkpoint)
assert(Disabled({X = 40, Z = 300}, 2000) == 2000)
local NearbyLakes = {Bodies = {
	{Height = 1705, Triangles = Rectangle(-300, 100, -60, 500)},
	{Height = 1805, Triangles = Rectangle(60, 100, 300, 500)},
}}
local Overlap = ShorelineBlend.New(WaterData.ForTile(NearbyLakes, Tile, 120), 120, Checkpoint)
assert(math.abs(Overlap({X = 0, Z = 300}, 2000) - (2000 + 1705 + 1805) / 3) < 1e-8)
assert(math.abs(Overlap({X = -0.001, Z = 300}, 2000) - Overlap({X = 0.001, Z = 300}, 2000)) < 0.01)
local Cancelled = false
assert(not pcall(ShorelineBlend.New, table.create(32, WaterData.ForTile(RectangleWater, Tile)[1]), 120, function()
	Cancelled = true
	error("cancelled")
end))
assert(Cancelled)
print("PASS bounded continuous shore falloff, exact endpoints, overlapping lake bands, and cancellation")
local BlendedMesh = Build(Tile, RectangleWater)
local ChangedInterior = 0
for Index = 1, BlendedMesh.SurfaceVertexCount do
	local Position = BlendedMesh.Positions[Index]
	if Position.X > 0 and Position.X < Tile.Size and Position.Z > 0 and Position.Z < Tile.Size
		and (Position.X < 100 or Position.X > 500 or Position.Z < 100 or Position.Z > 500) then
		local Original = HeightSampler.Sample(Grid, Position.X, Position.Z)
		assert(math.abs(Position.Y - Blend(Position, Original)) < 0.000001,
			"Refined land vertex did not use the continuous shoreline height field")
		if math.abs(Position.Y - Original) > 0.000001 then ChangedInterior += 1 end
	end
end
assert(ChangedInterior > 0)
print("PASS clipped and conformity-created land vertices use the same shoreline height field")
for _, Faces in {Rectangle(11, 12, 23, 26), Rectangle(85, 97, 555, 691), {{51, 40, 1300, 130, 960, 1300}}} do
	local Mesh = Build(Tile, Layer(Faces))
	local Expected = 0
	for _, Face in Faces do Expected += ((Face[3] - Face[1]) * (Face[6] - Face[2]) - (Face[4] - Face[2]) * (Face[5] - Face[1])) / 2 end
	assert(math.abs(Audit(Mesh) - Expected) < 0.02)
	assert(Mesh.WaterTriangleCount > 0)
end
print("PASS sub-grid and irregular shoreline lakes are level, manifold, upward-facing, and cover the exact surface")

local Ring = {}
for _, Bounds in {{200, 200, 800, 300}, {200, 700, 800, 800}, {200, 300, 300, 700}, {700, 300, 800, 700}} do
	for _, Face in Rectangle(table.unpack(Bounds)) do table.insert(Ring, Face) end
end
local RingMesh = Build(Tile, Layer(Ring))
assert(math.abs(Audit(RingMesh) - (600 ^ 2 - 400 ^ 2)) < 0.02)
print("PASS a lake island stays land without overlapping or missing triangles")

for _, Mode in {"Grid", "Irregular"} do
	for _, Seed in {0, 2, 73} do
		local Options = table.clone(Settings)
		Options.Mesher, Options.TerrainSeed = Mode, Seed
		local Water = Layer(Rectangle(85, 97, 555, 691))
		local Mesh = Build(Tile, Water, Config.Resolve(Options))
		assert(math.abs(Audit(Mesh) - 470 * 594) < 0.02)
		Options.ElevationExaggeration, Options.StudsPerMeter = 2, 0.1
		local Changed = Build(Tile, Water, Config.Resolve(Options))
		assert(Serde.encode("json", Mesh) == Serde.encode("json", Changed))
	end
end
print("PASS both meshers, multiple seeds, and scale/steepness-independent water geometry")

local Water = Layer({{-555, 55, 777, 377, 93, 1555}, {-555, 55, 93, 1555, -1300, 911}})
local LeftTile = {Id = "-1:0@1920", MinX = -1920, MinZ = 0, Size = 1920, Column = -1, Row = 0}
local Left, Right = Build(LeftTile, Water), Build(Tile, Water)
Audit(Left)
Audit(Right)
local function Border(Mesh, Position, Axis)
	Axis = Axis or "X"
	local Other = if Axis == "X" then "Z" else "X"
	local Result = {}
	for Index = 1, Mesh.SurfaceVertexCount do
		local Point = Mesh.Positions[Index]
		if Point[Axis] == Position then table.insert(Result, {Z = Point[Other], Y = Point.Y}) end
	end
	table.sort(Result, function(First, Second) return First.Z < Second.Z end)
	return Result
end
local function Compare(First, Second)
	for _, Point in First do
		local Found = false
		for Index = 1, #Second - 1 do
			local Start, Finish = Second[Index], Second[Index + 1]
			if Point.Z >= Start.Z and Point.Z <= Finish.Z then
				local Height = Start.Y + (Finish.Y - Start.Y) * (Point.Z - Start.Z) / (Finish.Z - Start.Z)
				assert(math.abs(Height - Point.Y) < 0.00001, "Lake seam height mismatch")
				Found = true
				break
			end
		end
		assert(Found)
	end
end
Compare(Border(Left, 1920), Border(Right, 0))
Compare(Border(Right, 0), Border(Left, 1920))
print("PASS cross-chunk shoreline and land borders describe the same continuous 3D curve")

local Offshore = Layer(Rectangle(-20, 170, -2, 333))
local OffshoreLeft, OffshoreRight = Build(LeftTile, Offshore), Build(Tile, Offshore)
Audit(OffshoreLeft)
Audit(OffshoreRight)
assert(OffshoreRight.WaterTriangleCount == 0)
assert(#WaterData.ForTile(Offshore, Tile, 0) == 0 and #WaterData.ForTile(Offshore, Tile, 120) == 2)
Compare(Border(OffshoreLeft, 1920), Border(OffshoreRight, 0))
Compare(Border(OffshoreRight, 0), Border(OffshoreLeft, 1920))
local Adjusted = 0
for Index = 1, OffshoreRight.SurfaceVertexCount do
	local Position = OffshoreRight.Positions[Index]
	local Original = HeightSampler.Sample(Grid, Position.X, Position.Z)
	if math.abs(Position.Y - Original) > 0.000001 then
		Adjusted += 1
		assert(Position.X < 120, "Shore adjustment changed distant vertices")
	end
end
assert(Adjusted > 0, "A land-only neighboring chunk missed the shoreline band")
print("PASS shore halos modify land-only neighboring chunks without seam gaps or distant vertex changes")

local Empty = Build(Tile, {Bodies = {}})
local Baseline = Mesher.Build({Tile = Tile, Grid = Grid}, Settings, Checkpoint)
assert(Serde.encode("json", Empty) == Serde.encode("json", Baseline))
local Calls = 0
assert(not pcall(Mesher.Build, {Tile = Tile, Grid = Grid, Water = WaterData.ForTile(Water, Tile)}, Settings, function()
	Calls += 1
	if Calls == 40 then error("cancelled") end
end))
for _, Overrides in {{WaterMode = "Ocean"}, {WaterMode = "Lakes"}, {WaterMode = "Lakes", RegionRadiusMeters = 5000}} do
	assert(not pcall(Config.Resolve, Overrides))
end
local Dry = table.clone(Settings)
Dry.WaterMode = "None"
assert(TileMath.CacheKey(Grid.Id, Tile, Settings) ~= TileMath.CacheKey(Grid.Id, Tile, Dry))
local WithoutBlend = table.clone(Settings)
WithoutBlend.ShorelineBlendMeters = 0
WithoutBlend = Config.Resolve(WithoutBlend)
assert(TileMath.CacheKey(Grid.Id, Tile, Settings) ~= TileMath.CacheKey(Grid.Id, Tile, WithoutBlend))
local DryWithDifferentWidth = table.clone(Dry)
DryWithDifferentWidth.ShorelineBlendMeters = 0
assert(TileMath.CacheKey(Grid.Id, Tile, Dry) == TileMath.CacheKey(Grid.Id, Tile, DryWithDifferentWidth))
for _, Value in {-1, 241, math.huge, 0 / 0, "120"} do
	assert(not pcall(Config.Resolve, {ShorelineBlendMeters = Value}))
end
assert(Config.Resolve({ShorelineBlendMeters = 0}).ShorelineBlendMeters == 0)
assert(Config.Resolve({ShorelineBlendMeters = 240}).ShorelineBlendMeters == 240)
print("PASS empty-water identity, cancellation, opt-in validation, and isolated mesh cache keys")

do
	local PreviousGrid = Grid
	for _, Spacing in {240, 120, 60} do
		local SourceSpacing = math.min(Spacing, 120)
		local Width = 7680 / SourceSpacing + 3
		Grid = {
			Id = "resolution-" .. SourceSpacing, Latitude = 46.498, Longitude = 7.727,
			MinX = -3840 - SourceSpacing, MinZ = -3840 - SourceSpacing,
			Spacing = SourceSpacing, Width = Width, Height = Width, Heights = {},
		}
		for Row = 0, Width - 1 do
			for Column = 0, Width - 1 do
				table.insert(Grid.Heights, 1700 + (Grid.MinX + Column * SourceSpacing) * 0.002
					+ (Grid.MinZ + Row * SourceSpacing) * 0.003)
			end
		end
		for _, Mode in {"Grid", "Irregular"} do
			local Options = table.clone(Settings)
			Options.SampleSpacingMeters = Spacing
			Options.Mesher = Mode
			Options = Config.Resolve(Options)
			local West, East = Build(LeftTile, Water, Options), Build(Tile, Water, Options)
			Audit(West)
			Audit(East)
			Compare(Border(West, 1920), Border(East, 0))
			Compare(Border(East, 0), Border(West, 1920))
			local Small = Build(Tile, Layer(Rectangle(11, 12, 23, 26)), Options)
			assert(math.abs(Audit(Small) - 168) < 0.02)
			local Repeated = Build(Tile, Water, Options)
			assert(Serde.encode("json", East) == Serde.encode("json", Repeated))
		end
	end
	Grid = PreviousGrid
end
print("PASS all three resolutions: deterministic lake geometry, fine DEM sampling, manifold surfaces and negative-coordinate seams")

local function BankMetrics(Mesh)
	local WaterVertices = {}
	for Offset = 1, Mesh.SurfaceTriangleCount * 3, 3 do
		if Mesh.FaceColors and Mesh.FaceColors[(Offset + 2) / 3] == 4 then
			for Corner = 0, 2 do WaterVertices[Mesh.Indices[Offset + Corner]] = true end
		end
	end
	local Steep, Maximum = 0, 0
	for Offset = 1, Mesh.SurfaceTriangleCount * 3, 3 do
		local FirstIndex, SecondIndex, ThirdIndex = Mesh.Indices[Offset], Mesh.Indices[Offset + 1], Mesh.Indices[Offset + 2]
		if Mesh.FaceColors and Mesh.FaceColors[(Offset + 2) / 3] == 0
			and (WaterVertices[FirstIndex] or WaterVertices[SecondIndex] or WaterVertices[ThirdIndex]) then
			local First, Second, Third = Mesh.Positions[FirstIndex], Mesh.Positions[SecondIndex], Mesh.Positions[ThirdIndex]
			local Area = Geometry.Orient(First, Second, Third)
			local Horizontal = ((Second.Y - First.Y) * (Third.Z - First.Z) - (Third.Y - First.Y) * (Second.Z - First.Z)) / Area
			local Vertical = ((Second.X - First.X) * (Third.Y - First.Y) - (Third.X - First.X) * (Second.Y - First.Y)) / Area
			local Angle = math.deg(math.atan(math.sqrt(Horizontal ^ 2 + Vertical ^ 2)))
			Maximum = math.max(Maximum, Angle)
			if Angle > 80 then Steep += 1 end
		end
	end
	return Steep, Maximum
end

if Process.args[1] then
	local Bundle = Serde.decode("json", FileSystem.readFile(Process.args[1]))
	WaterData.Validate(Bundle.Manifest, "Lakes")
	local Total = 0
	local OldSteep, NewSteep, OldMaximum, NewMaximum = 0, 0, 0, 0
	local Meshes = {}
	for _, Pack in Bundle.Packs do
		for _, Entry in Pack.Tiles do
			local Chunk = {Id = Entry.Column .. ":" .. Entry.Row .. "@1920", Column = Entry.Column, Row = Entry.Row,
				MinX = Entry.Column * 1920, MinZ = Entry.Row * 1920, Size = 1920}
			local Mesh = Mesher.Build({Tile = Chunk, Grid = Entry.Grid,
				Water = WaterData.ForTile(Bundle.Manifest.Water, Chunk, Settings.ShorelineBlendMeters)}, Settings, Checkpoint)
			local OldMesh = Mesher.Build({Tile = Chunk, Grid = Entry.Grid,
				Water = WaterData.ForTile(Bundle.Manifest.Water, Chunk)}, WithoutBlend, Checkpoint)
			assert(Mesh.SurfaceTriangleCount == OldMesh.SurfaceTriangleCount and Mesh.WaterTriangleCount == OldMesh.WaterTriangleCount,
				"Height blending changed lake topology")
			local Before, BeforeMaximum = BankMetrics(OldMesh)
			local After, AfterMaximum = BankMetrics(Mesh)
			OldSteep, NewSteep = OldSteep + Before, NewSteep + After
			OldMaximum, NewMaximum = math.max(OldMaximum, BeforeMaximum), math.max(NewMaximum, AfterMaximum)
			Total += Mesh.WaterTriangleCount
			Audit(Mesh, true)
			Meshes[Chunk.Column .. ":" .. Chunk.Row] = Mesh
			print("Lake fixture", Chunk.Id, Mesh.SurfaceTriangleCount, Mesh.WaterTriangleCount)
		end
	end
	for _, Mesh in Meshes do
		local Adjacent = Meshes[(Mesh.Tile.Column + 1) .. ":" .. Mesh.Tile.Row]
		if Adjacent then
			Compare(Border(Mesh, 1920), Border(Adjacent, 0))
			Compare(Border(Adjacent, 0), Border(Mesh, 1920))
		end
		Adjacent = Meshes[Mesh.Tile.Column .. ":" .. (Mesh.Tile.Row + 1)]
		if Adjacent then
			Compare(Border(Mesh, 1920, "Z"), Border(Adjacent, 0, "Z"))
			Compare(Border(Adjacent, 0, "Z"), Border(Mesh, 1920, "Z"))
		end
	end
	assert(Total > 0, "Fixture does not contain rendered lakes")
	print("PASS processor bundle validated and all lake chunks meshed:", Total, "water triangles")
	print(string.format("Bank faces steeper than 80 degrees: %d -> %d; maximum %.2f -> %.2f degrees",
		OldSteep, NewSteep, OldMaximum, NewMaximum))
	assert(OldSteep > 0 and NewSteep < OldSteep / 2, "Lake transition did not sufficiently reduce pinched banks")
end
