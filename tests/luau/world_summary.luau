local fs, luau = require("@lune/fs"), require("@lune/luau")
local function Load(Name, Environment)
	return luau.load(fs.readFile("ServerScriptService/EarthServer/" .. Name .. ".luau"), {environment = Environment or {}})()
end
local Build, Compute = Load("BuildProfiler"), Load("ComputeProfiler")
local Summary = Load("WorldSummary", {script = {Parent = {BuildProfiler = Build, ComputeProfiler = Compute}}, require = function(Value) return Value end})
local B, C = Build.NewTotals(), Compute.NewTotals()
B.TotalMilliseconds, B.YieldMilliseconds, B.YieldCount, B.MaxMilliseconds, B.SlowestTile = 3476.9, 1118.5, 197, 333.2, "0:0@1920"
C.TotalMilliseconds, C.YieldMilliseconds, C.YieldCount, C.MaxMilliseconds, C.SlowestTile = 3644.6, 2976.4, 218, 550.1, "0:0@1920"
for _, Name in {"Points", "Triangulation", "Water", "Sampling", "Assembly", "Appearance"} do C.WaitMilliseconds[Name], C.WaitCounts[Name] = 100, 10 end
local Values = {Generation=1, ReadyChunks=12, HttpRequests=7, DownloadBytes=304947, ElapsedSeconds=21.87, ServerMemoryMb=511.3,
	ComputeMilliseconds=3644.6, BuildMilliseconds=3476.9, FetchMilliseconds=8790, SurfaceTriangles=27886, WaterTriangles=3098,
	AppearanceImageryFaces=23912, AppearancePaletteFaces=876, AppearanceClassFallbackFaces=428, AppearanceMaskedWaterFaces=3098}
local Status = {GetAttribute = function(_, Name) return Values[Name] end}
Values.AppearanceWaterImageryFaces, Values.AppearanceWaterPaletteFaces = 3000, 98
Values.AppearanceWaterInterpolatedFaces = 0
Values.FoliageCandidates1x,Values.FoliageCandidates2x,Values.FoliageCandidates4x,Values.FoliageDataBytes=70,140,233,10240
Values.FoliageCandidates8x=466
local Settings = {RegionRadiusMeters=2000, SampleSpacingMeters=60, ElevationExaggeration=1, Mesher="Irregular", Executor="Serial", RenderMode="Grouped",
	TileBatchSize=2, CollisionFidelity="Default", ComputeBudgetMilliseconds=3, BudgetMilliseconds=1.5, Provider="Http", TileServiceMode="OnDemand", ShorelineBlendMeters=120,
	ProfileBuild=true, ProfileCompute=true}
local Grid = {WorldRevision=string.rep("a", 64), Spacing=60, Provider="Copernicus", Latitude=46.498, Longitude=7.727, VerticalDatum="EGM2008", FallbackReason="",
	Water = {Bodies={1,2,3,4,5}, Skipped={1}}, Appearance={PreparationMilliseconds=5220, LandCoverValidSamples=1000, ImageryValidSamples=976, SampleCount=1000}}
local Render = {VisualTriangles=31138, CollisionTriangles=31138, MeshParts=62, VisualParts=50, CollisionParts=12, GrassParts=12, RockParts=12, SnowParts=10, WaterParts=5, SandParts=11,
	ColliderMilliseconds=795.5, VisualMilliseconds=2065.9}
local Text = Summary.Format(Status, Settings, Grid, {PreparationMilliseconds=8510}, Render, B, C, {Biome="alps-prototype",Count=233,Milliseconds=5722.2})
local Lines = 0
for Line in string.gmatch(Text, "[^\n]+") do Lines += 1; assert(#Line <= 100, Line) end
assert(Lines <= 24)
assert(string.find(Text, "1/2/4/8x 70/140/233/466 | 10KiB | plan 5.72s", 1, true))
assert(string.find(Text, "request prep 8.51s", 1, true))
assert(string.find(Text, "cached source prep 5.22s", 1, true))
assert(string.find(Text, "water RGB/fill/blue 3000/0/98", 1, true))
print(Text)
print("PASS full Dual/foliage summary: <=24 lines, <=100 columns, cold/warm provenance and planning remain distinct")
Settings.StreamMode = "Prototype"
Values.WaterPreparationTotalMilliseconds, Values.WaterPreparationFetchMilliseconds = 55000,21000
Values.WaterPreparationSampleMilliseconds, Values.WaterPreparationNetworkMilliseconds = 28000,5000
Values.StreamSegments, Values.RenderStreamTriangles, Values.RenderStreamParts = 682, 6503, 7
local StreamText = Summary.Format(Status, Settings, Grid, {PreparationMilliseconds=8510}, Render, B, C, {Biome="alps-prototype",Milliseconds=5722.2})
local StreamLines = 0
for Line in string.gmatch(StreamText, "[^\n]+") do StreamLines += 1; assert(#Line <= 100, Line) end
assert(StreamLines <= 24 and string.find(StreamText, "Streams | edges 682 | faces 6503 | parts 7", 1, true))
assert(string.find(StreamText,"Water prep 55.00s | fetch 21.00 | samples 28.00 | network 5.00 (wall)",1,true))
print("PASS stream timing summary fits the same 24-line screenshot budget")
Settings.RegionRadiusMeters, Settings.SourceRegionRadiusMeters = 10000, 20000
local SubsetText = Summary.Format(Status, Settings, Grid, {PreparationMilliseconds=8510}, Render, B, C, {Biome="alps-prototype",Milliseconds=5722.2})
assert(string.find(SubsetText, "10.0km", 1, true) and string.find(SubsetText, "source 20km", 1, true))
for Line in string.gmatch(SubsetText, "[^\n]+") do assert(#Line <= 100, Line) end
Settings.FoliageForestRegion=true
local RegionalText=Summary.Format(Status,Settings,Grid,{PreparationMilliseconds=8510},Render,B,C,{Biome="alps-prototype",Milliseconds=5722.2})
assert(string.find(RegionalText,"Foliage baseline 1/2/4/8x",1,true))
print("PASS regional compact counts are labelled baseline; client canopy counts remain separate")
