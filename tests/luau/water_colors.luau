local fs, luau = require("@lune/fs"), require("@lune/luau")
local Modules, Load = {}, nil
Load = function(Name)
	if Modules[Name] then return Modules[Name] end
	Modules[Name] = luau.load(fs.readFile("ReplicatedStorage/EarthShared/" .. Name .. ".luau"), {
		environment = {script = {Parent = setmetatable({}, {__index = function(_, Key) return Key end})}, require = Load},
	})()
	return Modules[Name]
end
local Colors, Appearance, Rules, Water = Load("WaterColorLookup"), Load("SurfaceAppearance"), Load("AppearanceRules"), Load("WaterData")
local function Checkpoint() end
local function Grid(X)
	return {MinX = X, MinZ = 0, Spacing = 60, Width = 3, Height = 3,
		Appearance = {Classes = table.create(9, 0), Rgb = table.create(9, -1)}}
end
local Layer = {Bodies = {
	{Triangles = {{0, 0, 240, 0, 240, 120}, {0, 0, 240, 120, 0, 120}}},
	{Triangles = {{300, 0, 420, 0, 300, 120}}},
}}
local Left, Right = {MinX = 0, MinZ = 0, Size = 120}, {MinX = 120, MinZ = 0, Size = 120}
local LeftGrid, RightGrid = Grid(0), Grid(120)
LeftGrid.Appearance.Classes[5], LeftGrid.Appearance.Rgb[5] = 80, 0x315569
local Seeds = {}
Colors.AddGrid(Seeds, Left, LeftGrid, Water.ForTile(Layer, Left, 0), Checkpoint, Appearance.Sample)
Colors.AddGrid(Seeds, Right, RightGrid, Water.ForTile(Layer, Right, 0), Checkpoint, Appearance.Sample)
local Trees = Colors.Build(Seeds, Checkpoint)
assert(Colors.Sample(Trees, 1, 200, 60) == 0x315569, "One sample must reach the unsampled part of the same body")
assert(Colors.Sample(Trees, 2, 320, 20) == -1, "Other lakes must not borrow colors")
local Reversed = {}
Colors.AddGrid(Reversed, Right, RightGrid, Water.ForTile(Layer, Right, 0), Checkpoint, Appearance.Sample)
Colors.AddGrid(Reversed, Left, LeftGrid, Water.ForTile(Layer, Left, 0), Checkpoint, Appearance.Sample)
assert(Colors.Sample(Colors.Build(Reversed, Checkpoint), 1, 200, 60) == Colors.Sample(Trees, 1, 200, 60))
local Mesh = {Tile = Right, SurfaceTriangleCount = 1, FaceSurfaces = {"Water"}, Indices = {1, 2, 3},
	Positions = {{X = 30, Y = 100, Z = 10}, {X = 60, Y = 100, Z = 10}, {X = 30, Y = 100, Z = 40}},
	Normals = {{Y = 1}, {Y = 1}, {Y = 1}}}
Appearance.Apply(Mesh, RightGrid, Checkpoint, Water.ForTile(Layer, Right, 0), Trees)
assert(Mesh.FaceRgb[1] == 0x315569 and Mesh.FaceSurfaces[1] == "Water" and Mesh.FaceLandCover[1] == 80)
assert(Mesh.AppearanceCounts.WaterInterpolatedFaces == 1 and Mesh.AppearanceCounts.WaterPaletteFaces == 0)
Appearance.Apply(Mesh, RightGrid, Checkpoint, Water.ForTile(Layer, Right, 0), {})
assert(Mesh.FaceRgb[1] == Rules.PaletteColor("Water") and Mesh.AppearanceCounts.WaterPaletteFaces == 1)
print("PASS body-wide single-hit fill across tiles, lake isolation, stable load order, blue fallback and semantic water tags")

local Points = {}
for Index = 1, 500 do
	local X, Z = (Index * 137) % 1999 - 1000, (Index * 83) % 997 - 500
	Points[tostring(Index)] = {X = X, Z = Z, Color = Rules.Pack(Index % 256, Index * 7 % 256, Index * 19 % 256)}
end
local Tree = Colors.Build({[1] = Points}, Checkpoint)
for Index = 1, 80 do
	local X, Z = Index * 61 - 2100, Index * 97 % 1200 - 600
	local Nearest = {}
	for _, Point in Points do table.insert(Nearest, {Point = Point, Distance = (Point.X - X) ^ 2 + (Point.Z - Z) ^ 2}) end
	table.sort(Nearest, function(A, B)
		return A.Distance < B.Distance or (A.Distance == B.Distance and (A.Point.X < B.Point.X
			or (A.Point.X == B.Point.X and A.Point.Z < B.Point.Z)))
	end)
	local R, G, B, Total = 0, 0, 0, 0
	for N = 1, 3 do
		local Entry = Nearest[N]
		local Weight, Color = 1 / Entry.Distance, Entry.Point.Color
		Total += Weight
		R += math.floor(Color / 65536) * Weight
		G += math.floor(Color / 256) % 256 * Weight
		B += Color % 256 * Weight
	end
	assert(Colors.Sample(Tree, 1, X, Z) == Rules.Pack(R / Total, G / Total, B / Total), "Spatial lookup differs from full-scan interpolation")
end
local Ties = Colors.Build({[1] = {
	A = {X = -1, Z = 0, Color = 0x000000}, B = {X = 0, Z = -1, Color = 0x000000},
	C = {X = 0, Z = 1, Color = 0x000000}, D = {X = 1, Z = 0, Color = 0xFFFFFF},
}}, Checkpoint)
assert(Colors.Sample(Ties, 1, 0, 0) == 0, "Equidistant samples need a deterministic tie break")
assert(Colors.Sample(Ties, 1, 1, 0) == 0xFFFFFF, "Exact sample color must be retained")
assert(not pcall(Colors.AddGrid, {}, Left, LeftGrid, Water.ForTile(Layer, Left, 0), function() error("cancelled") end))
assert(not pcall(Colors.Build, {[1] = Points}, function() error("cancelled") end))
print("PASS nearest-three spatial lookup matches full-scan oracle, deterministic ties, exact colors and cancellation")

local Shared = {}
for _, Name in {"WaterData", "Resolution", "AppearanceData", "WaterColorLookup", "SurfaceAppearance"} do Shared[Name] = Load(Name) end
local Dependencies = {HttpJson = {}, HttpRegionJob = {}, HttpTileBatch = {}, TileProvider = {}}
local Now = 0
local Provider = luau.load(fs.readFile("ServerScriptService/EarthServer/HttpTileProvider.luau"), {environment = {
	os = {clock = function() return Now end},
	script = {Parent = Dependencies}, require = function(Value) return Value end,
	game = {GetService = function() return {WaitForChild = function() return Shared end} end},
}})()
Left.Id, Right.Id = "left", "right"
local Fetches = {}
local ProgressSamples = {}
local Source = setmetatable({Settings = {AppearanceMode = "Dual", ShorelineBlendMeters = 0},
	StartupProgress = function(Sample) table.insert(ProgressSamples,table.clone(Sample)) end,
	Grid = {Water = Layer}, Tiles = {Left, Right}, FetchGrid = function(_, Tile)
		Now += 0.2
		Fetches[Tile.Id] = (Fetches[Tile.Id] or 0) + 1
		return if Tile == Left then LeftGrid else RightGrid
	end}, Provider)
local function Step() Now += 0.005 end
local First = Source:GetTile(Left, Step)
local Prep = Source.WaterPreparation
assert(Prep.Phase=="Ready" and Prep.TilesDone==2 and Prep.TilesTotal==2)
assert(Source.PollWaterPreparationProgress==nil, "Completed preparation must release its progress poller")
assert(Prep.FetchMilliseconds >= 400 and Prep.SampleMilliseconds > 0 and Prep.NetworkMilliseconds > 0)
assert(math.abs(Prep.TotalMilliseconds-Prep.FetchMilliseconds-Prep.SampleMilliseconds-Prep.NetworkMilliseconds-Prep.ScanMilliseconds)<1e-7)
assert(#ProgressSamples >= 3 and ProgressSamples[1].TilesDone==0 and ProgressSamples[#ProgressSamples].Phase=="Ready")
for Index=2,#ProgressSamples do assert(ProgressSamples[Index].TotalMilliseconds>=ProgressSamples[Index-1].TotalMilliseconds) end
local ProgressCount=#ProgressSamples
assert(Fetches.left == 1 and Fetches.right == 1)
local Second = Source:GetTile(Right, Checkpoint)
assert(#ProgressSamples==ProgressCount, "Prepared colors must not rerun timing/progress")
assert(Fetches.left == 1 and Fetches.right == 1, "Prepared imagery must reuse the fetched grids")
assert(next(Source.PreparedGrids) == nil, "Consumed prefetched grids must be released")
assert(Colors.Sample(Second.WaterColors, 1, 200, 60) == 0x315569)
assert(First.WaterColors[1] == Second.WaterColors[1], "Tile lookups must share the body-wide color field")
local Failed = setmetatable({Settings = Source.Settings, Grid = Source.Grid, Tiles = Source.Tiles,
	FetchGrid = function() error("fetch failed") end}, Provider)
assert(not pcall(Failed.GetTile, Failed, Left, Checkpoint))
assert(Failed.WaterColorState == "Failed")
assert(not pcall(Failed.GetTile, Failed, Right, Checkpoint), "Failed preparation must propagate to later consumers")
print("PASS provider prepares shared colors once, fetches each source tile once, releases grids and propagates failures")
print("PASS water startup progress is monotonic and phase wall times reconcile without refetching")

-- Actor-safe string dictionaries retain sparse/high body IDs after transport.
local Sparse = Colors.Build({[137] = {a={X=0,Z=0,Color=0x315569}, b={X=100,Z=100,Color=0x39788C}}}, Checkpoint)
Sparse[137].InheritedFromNetwork = true
local Transfer = {["137"] = Sparse[137]}
local Serde = require("@lune/serde")
local Received = Serde.decode("json", Serde.encode("json", Transfer))
for _, Point in {{0,0},{50,50},{100,100},{-120,230}} do
 assert(Colors.Sample(Sparse,137,Point[1],Point[2]) == Colors.Sample(Received,137,Point[1],Point[2]))
end
assert(Received["137"].InheritedFromNetwork and Colors.Sample(Received,138,0,0)==-1)
print("PASS sparse lake IDs and inherited colors survive a string-keyed Actor transport dictionary")
