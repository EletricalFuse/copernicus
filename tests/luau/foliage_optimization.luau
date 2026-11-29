local fs, luau = require("@lune/fs"), require("@lune/luau")
local function Placement(Path, Instrument, FullScan)
	local Counts = {Tests = 0}
	local Source = fs.readFile(Path)
	if Instrument then Source = string.gsub(Source, "local Denominator =", "Counts.Tests += 1; local Denominator =") end
	if FullScan then Source = string.gsub(Source, "for _, Face in Buckets%[Key%] or {} do", "for Face = 1, Mesh.SurfaceTriangleCount do") end
	return luau.load(Source, {environment = {Counts = Counts}})(), Counts
end
local New, NewCounts = Placement("ReplicatedStorage/EarthShared/FoliagePlacement.luau", true)
local Old, OldCounts = Placement("ReplicatedStorage/EarthShared/FoliagePlacement.luau", true, true)
local Fast = Placement("ReplicatedStorage/EarthShared/FoliagePlacement.luau", false)
local Slow = Placement("ReplicatedStorage/EarthShared/FoliagePlacement.luau", false, true)
-- Compare indexed geometry with a full scan under the same density policy.
local Biomes = luau.load(fs.readFile("ReplicatedStorage/EarthShared/BiomeRules.luau"))()
local function Equal(A, B)
	assert(#A == #B, "Candidate count changed")
	for Index, Item in A do
		for Field, Value in Item do assert(Value == B[Index][Field], "Candidate field/order changed") end
	end
end
local function NoWait() end
local function DenseMesh(Spacing, Origin)
	local Size, Segments = 1920, 1920 / Spacing
	local Mesh = {Tile = {MinX = Origin, MinZ = -1920, Size = Size}, Positions = {}, Indices = {}, FaceLandCover = {}, FaceSurfaces = {}, SurfaceTriangleCount = 0}
	for Row = 0, Segments do for Column = 0, Segments do
		table.insert(Mesh.Positions, {X = Column * Spacing, Z = Row * Spacing,
			Y = 1500 + Column * 2 + Row * 3 + math.sin(Column * 0.4) * 10})
	end end
	for Row = 0, Segments - 1 do for Column = 0, Segments - 1 do
		local A = Row * (Segments + 1) + Column + 1
		for _, Triple in {{A, A + 1, A + Segments + 2}, {A, A + Segments + 2, A + Segments + 1}} do
			for _, Index in Triple do table.insert(Mesh.Indices, Index) end
			Mesh.SurfaceTriangleCount += 1
			local Class = ({10, 20, 30, 60, 70, 0})[(Row + Column) % 6 + 1]
			table.insert(Mesh.FaceLandCover, Class)
			table.insert(Mesh.FaceSurfaces, if (Row + Column) % 11 == 0 then "Water" else if Class == 70 then "Snow" else "Grass")
		end
	end end
	return Mesh
end

local Benchmark
for _, Spacing in {60, 120, 240} do for _, Origin in {-1920, 0, 73.125} do
	local Mesh = DenseMesh(Spacing, Origin)
	for _, Seed in {1, 17, 999} do for _, Biome in {Biomes.Resolve(46.498, 7.727), Biomes.Resolve(33, -112), Biomes.Resolve(25, 15)} do
		local Settings = {TerrainSeed = Seed, ElevationExaggeration = 1.75}
		Equal(Old.Plan(Mesh, Settings, Biome, NoWait), New.Plan(Mesh, Settings, Biome, NoWait))
	end end
	if Spacing == 60 and Origin == 0 then Benchmark = Mesh end
end end
print("PASS exact candidate equality: resolutions, seeds, negative/offset tiles, slopes, classes, lakes and biomes")

local X = (0.2 + 0.6 * New.Random(0, 0, 17, 1)) * 120
local Z = (0.2 + 0.6 * New.Random(0, 0, 17, 2)) * 120
local Special = {Tile = {MinX = X - 120, MinZ = Z - 120, Size = 240}, Positions = {
	{X=0,Y=1000,Z=0},{X=240,Y=1000,Z=0},{X=240,Y=1000,Z=240},{X=0,Y=1000,Z=240}},
	Indices = {1,1,1,1,2,3,1,2,3,1,3,4}, SurfaceTriangleCount = 4,
	FaceLandCover = {10,0,10,10}, FaceSurfaces = {"Grass","Grass","Grass","Grass"}}
local Settings, Biome = {TerrainSeed = 17, ElevationExaggeration = 1}, Biomes.Resolve(46.498, 7.727)
Equal(Old.Plan(Special, Settings, Biome, NoWait), New.Plan(Special, Settings, Biome, NoWait))
assert(not pcall(Fast.Plan, Benchmark, Settings, Biome, function() error("cancelled") end))
local Missing = DenseMesh(240, 0)
Missing.FaceLandCover = nil
assert(#Fast.Plan(Missing, Settings, Biome, function() error("should not index") end) == 0)
print("PASS first-face ties, duplicate/degenerate triangles, exact bucket boundary, cancellation and missing appearance")

local Modules = {}
local Parent = setmetatable({}, {__index = function(_, Name) return Name end})
local Load
Load = function(Name)
	if not Modules[Name] then
		Modules[Name] = luau.load(fs.readFile("ReplicatedStorage/EarthShared/" .. Name .. ".luau"), {environment = {script = {Parent = Parent}, require = Load}})()
	end
	return Modules[Name]
end
local Config, Presets, Mesher = Load("Config"), Load("TestPresets"), Load("TerrainMesher")
for _, Spacing in {60, 120, 240} do for _, Mode in {"Grid", "Irregular"} do for _, Wet in {false, true} do
	local Options = table.clone(Presets.GetMaterials("Grouped", Spacing, "Dual"))
	Options.Mesher, Options.TerrainSeed = Mode, 17
	Options = Config.Resolve(Options)
	local Step, Origin = math.min(Spacing, 120), -1920
	local Width = 1920 / Step + 3
	local Tile = {Id="-1:0@1920", Column=-1, Row=0, MinX=Origin, MinZ=0, Size=1920}
	local Grid = {Id="synthetic", Latitude=46.498, Longitude=7.727, MinX=Origin-Step, MinZ=-Step, Spacing=Step,
		Width=Width, Height=Width, Heights={}, Appearance={Classes={},Rgb={}}}
	for Row = 0, Width - 1 do for Column = 0, Width - 1 do
		local Index = Row * Width + Column + 1
		Grid.Heights[Index] = 1500 + Column * Step * 0.03 + Row * Step * 0.02
		Grid.Appearance.Classes[Index], Grid.Appearance.Rgb[Index] = if Column % 4 == 0 then 20 else 10, 0x227733
	end end
	local Water = if Wet then {{BodyIndex=1, Height=1550, MinX=500, MaxX=1300, MinZ=500, MaxZ=1300,
		Points={{X=500,Z=500},{X=1300,Z=500},{X=500,Z=1300}}}} else nil
	local Mesh = Mesher.Build({Tile=Tile,Grid=Grid,Water=Water}, Options, NoWait)
	Equal(Old.Plan(Mesh, Options, Biome, NoWait), New.Plan(Mesh, Options, Biome, NoWait))
end end end
print("PASS real Grid/Irregular mesher outputs at 60/120/240m with and without refined lake boundaries")

OldCounts.Tests, NewCounts.Tests = 0, 0
Equal(Old.Plan(Benchmark, Settings, Biome, NoWait), New.Plan(Benchmark, Settings, Biome, NoWait))
assert(NewCounts.Tests * 20 < OldCounts.Tests, "Index did not remove the full scan bottleneck")
local function Time(P)
	local Started = os.clock()
	for _ = 1, 12 do P.Plan(Benchmark, Settings, Biome, NoWait) end
	return (os.clock() - Started) * 1000 / 12
end
local Before, After = Time(Slow), Time(Fast)
print(string.format("60m / %d faces: tests %d -> %d (%.1fx fewer); plan %.2f -> %.2fms (%.1fx faster), no budget waits", Benchmark.SurfaceTriangleCount, OldCounts.Tests, NewCounts.Tests, OldCounts.Tests / NewCounts.Tests, Before, After, Before / After))
