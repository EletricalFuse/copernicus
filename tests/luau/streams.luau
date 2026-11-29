local fs, luau, serde = require("@lune/fs"), require("@lune/luau"), require("@lune/serde")
local Modules, Load = {}, nil
Load = function(Name)
	if Modules[Name] then return Modules[Name] end
	Modules[Name] = luau.load(fs.readFile("ReplicatedStorage/EarthShared/" .. Name .. ".luau"), {
		environment = {script = {Parent = setmetatable({}, {__index = function(_, Key) return Key end})}, require = Load},
	})()
	return Modules[Name]
end
local Data, Ribbons, Rules = Load("StreamData"), Load("StreamRibbons"), Load("AppearanceRules")
local function LoadLayer(Name)
	return luau.load(fs.readFile("ServerStorage/EarthData/" .. Name .. ".luau"), {environment = {
		script = {Parent = setmetatable({}, {__index = function(_, Key) return Key end})},
		require = function(Chunk) return luau.load(fs.readFile("ServerStorage/EarthData/" .. Chunk .. ".luau"))() end,
	}})()
end
local Prototype = LoadLayer("AlpsStreams20km")
local Startup = Load("TestPresets").GetStartup()
Data.Validate(Prototype, Startup)
assert(Startup.StreamMode == "Prototype" and Startup.RegionRadiusMeters == 20000 and #Load("TileMath").Plan(Startup) == 384)
local Off = table.clone(Startup); Off.StreamMode = "None"
assert(Load("TileMath").CacheKey("dataset", {Id = "tile"}, Startup) ~= Load("TileMath").CacheKey("dataset", {Id = "tile"}, Off))
assert(not pcall(Load("Config").Resolve, {StreamMode = "Prototype", RegionRadiusMeters = 30000}))
assert(#Prototype.Edges == 44481 and #Prototype.Nodes == 45149 and #Prototype.Connections == 499)
local MediumLayer = LoadLayer("AlpsStreams5km")
local MediumSettings = table.clone(Load("TestPresets").GetMaterials("Grouped", 60, "Dual", 5000))
MediumSettings.StreamMode, MediumSettings.StreamLayerId = "Prototype", MediumLayer.Id
Data.Validate(MediumLayer, MediumSettings)
local SmallLayer = luau.load(fs.readFile("ServerStorage/EarthData/AlpsStreams.luau"))()
local SmallSettings = table.clone(Load("TestPresets").GetMaterials("Grouped", 60, "Dual", 2000))
SmallSettings.StreamMode, SmallSettings.StreamLayerId = "Prototype", SmallLayer.Id
Data.Validate(SmallLayer, SmallSettings)
assert(not pcall(Data.Validate, SmallLayer, Startup), "A smaller stream layer must not serve a larger world")
assert(not pcall(Data.Validate, Prototype, SmallSettings))
local WidthLayer = {Nodes = {{"a", 0, 60}, {"b", 120, 60}, {"c", 240, 60}},
	Edges = {{1, 2, 2, "estimated", true}, {2, 3, 2, "estimated", true}, {1, 3, 7, "mapped", false}}}
local WidthTile = {MinX = 0, MinZ = 0, Size = 300}
local WidthSegments = Data.ForTile(WidthLayer, WidthTile, {0x315569, 0x315569, 0x315569})
assert(serde.encode("json", WidthSegments) == serde.encode("json", Data.ForTile(WidthLayer, WidthTile, {0x315569, 0x315569, 0x315569})))
assert(#WidthSegments == 7 and WidthSegments[3][9] == WidthSegments[4][8], "Width must join at shared nodes")
assert(WidthSegments[7][8] == 7 and WidthSegments[7][9] == 7, "Mapped width must stay unchanged")
local Different = false
for Index = 1, 6 do
	local S = WidthSegments[Index]
	assert(S[8] >= 2 and S[8] <= 3 and S[9] >= 2 and S[9] <= 3)
	if S[8] ~= S[9] then Different = true end
end
assert(Different, "Estimated widths should vary along the course")
local NeighborSegments = Data.ForTile(WidthLayer, {MinX = 100, MinZ = 0, Size = 300}, {0x315569, 0x315569, 0x315569})
assert(serde.encode("json", WidthSegments) == serde.encode("json", NeighborSegments), "Tile boundaries must not change widths")
local Layer = {Nodes = {{"a", 0, 0}, {"b", 10, 0}, {"c", 20, 0}, {"unrelated", 21, 0}},
	Edges = {{1, 2, 2}, {2, 3, 2}}}
local Colors = Data.Colors(Layer, {[1] = 0x315569}, {}, {}, function() end)
assert(Colors[1] == 0x315569 and Colors[3] == 0x315569)
assert(Colors[4] == Rules.PaletteColor("Water"), "Nearby disconnected nodes must not inherit stream color")
Colors = Data.Colors(Layer, {[1] = 0x315569, [3] = 0xABCDEF}, {}, {}, function() end)
assert(Colors[2] == 0x315569, "Equal-distance color propagation must choose the stable source")
local TunnelLayer = {Nodes = {{"a", 0, 0}, {"b", 10, 0}, {"c", 20, 0}, {"d", 30, 0}, {"unrelated", 21, 1}},
	Edges = {{1, 2, 2}, {3, 4, 2}}, Connections = {{2, 3, 10, "culvert"}}}
local TunnelColors = Data.Colors(TunnelLayer, {[1] = 0x315569}, {}, {}, function() end)
assert(TunnelColors[4] == 0x315569 and TunnelColors[5] == Rules.PaletteColor("Water"))
local SurfaceOnly = table.clone(TunnelLayer); SurfaceOnly.Connections = nil
assert(serde.encode("json", Data.ForTile(TunnelLayer, WidthTile, TunnelColors))
	== serde.encode("json", Data.ForTile(SurfaceOnly, WidthTile, TunnelColors)), "Underground connections must not render")
assert(not Data.Near(Data.ForTile(TunnelLayer, WidthTile, TunnelColors), 15, 0, 0), "Underground crossings must not exclude surface foliage")
local HiddenSampleLayer = {Nodes = {{"surface", 0, 0}, {"underground", 10, 0}}, VisibleNodeCount = 1}
local HiddenSeeds = {}
Data.Collect(HiddenSampleLayer, HiddenSeeds, {MinX = 0, MinZ = 0, Width = 3, Height = 3, Spacing = 10,
	Appearance = {Classes = table.create(9, 80), Rgb = table.create(9, 0x315569)}}, function() end)
assert(HiddenSeeds[1] == 0x315569 and HiddenSeeds[2] == nil, "Underground nodes must not sample the surface above")
local Grid = {MinX = 0, MinZ = 0, Width = 3, Height = 3, Spacing = 60,
	Appearance = {Classes = table.create(9, 10), Rgb = table.create(9, 0x008800)}}
local Mesh = {Tile = {Id = "test", Column = 0, Row = 0, MinX = 0, MinZ = 0, Size = 120},
	Positions = {{X = 0, Y = 100, Z = 0}, {X = 120, Y = 160, Z = 0}, {X = 120, Y = 184, Z = 120}, {X = 0, Y = 124, Z = 120}},
	Indices = {1, 3, 2, 1, 4, 3}, SurfaceTriangleCount = 2, FaceSurfaces = {"Grass", "Grass"},
	FaceLandCover = {10, 10}, FaceRgb = {0x008800, 0x008800}}
local Segments = {{-10, 60, 130, 60, 2, 0x315569, 0x315569}}
local Ribbon = assert(Ribbons.Build(Mesh, Grid, Segments, function() end))
local Duplicate = assert(Ribbons.Build(Mesh, Grid, {Segments[1], Segments[1]}, function() end))
local Split = Ribbons.Partition(Ribbon, function() end, 1)
assert(#Split == Ribbon.SurfaceTriangleCount)
for Index, Part in Split do
 assert(#Part.Indices == 3 and #Part.Positions == 3 and Part.FaceRgb[1] == Ribbon.FaceRgb[Index])
 for Corner = 1, 3 do assert(Part.Positions[Corner] == Ribbon.Positions[Ribbon.Indices[(Index-1)*3+Corner]]) end
end
assert(not pcall(Ribbons.Partition, Ribbon, function() error("cancelled") end, 1))
assert(Duplicate.SurfaceTriangleCount == Ribbon.SurfaceTriangleCount, "Connected ribbons must not emit overlapping surfaces")
for _, P in Ribbon.Positions do
	assert(P.X >= -1e-8 and P.X <= 120 + 1e-8 and P.Z >= 59 - 1e-8 and P.Z <= 61 + 1e-8)
	assert(math.abs(P.Y - (100 + P.X * 0.5 + P.Z * 0.2 + 0.15)) < 1e-8, "Ribbon must conform to final terrain")
end
for _, Color in Ribbon.FaceRgb do assert(Color == 0x315569, "Land colors must not tint streams") end
assert(Data.Near(Segments, 60, 60, 0) and not Data.Near(Segments, 60, 64, 2))
local Tapered = {{0, 60, 120, 60, 6, 0x315569, 0x315569, 2, 6}}
local Taper = assert(Ribbons.Build(Mesh, Grid, Tapered, function() end))
for _, P in Taper.Positions do
	assert(math.abs(P.Z - 60) <= 1 + P.X / 60 + 0.06, "Ribbon must taper between endpoint widths")
end
assert(not Data.Near(Tapered, 10, 62, 0) and Data.Near(Tapered, 110, 62, 0), "Foliage exclusion must follow tapered widths")
Mesh.FaceSurfaces = {"Water", "Water"}
assert(Ribbons.Build(Mesh, Grid, Segments, function() end) == nil, "Lake faces must not receive duplicate ribbons")
Mesh.FaceSurfaces = {"Grass", "Grass"}
assert(not pcall(Ribbons.Build, Mesh, Grid, Segments, function() error("cancelled") end))
Mesh.Streams, Mesh.StreamMesh = Segments, Ribbon
local Candidates, Ground = Load("FoliagePlacement").Plan(Mesh, Startup, Load("BiomeRules").Resolve(46.498, 7.727), function() end)
for _, Candidate in Candidates do assert(not Data.Near(Segments, Candidate[2], Candidate[4], 2)) end
print("PASS bounded real OSM layer, graph color propagation/isolation, source-aware cache, sloped terrain ribbons, lake clipping, foliage exclusion and cancellation")

local Process = require("@lune/process")
if Process.args[1] then
	local Root = Process.args[1]
	local Manifest = serde.decode("json", fs.readFile(Root .. "/manifest.json"))
	if Manifest.RadiusMeters == 2000 then Startup, Prototype = SmallSettings, SmallLayer end
	if Manifest.RadiusMeters == 5000 then Startup, Prototype = MediumSettings, MediumLayer end
	local PreviousPath = Process.args[2]
	local Previous = if PreviousPath and PreviousPath ~= "--validate-only" then luau.load(fs.readFile(PreviousPath))() else nil
	local Grids, LakeSeeds, StreamSeeds, StreamConfidence = {}, {}, {}, {}
	for _, File in fs.readDir(Root) do
		if File ~= "manifest.json" and string.match(File, "%.json$") then
			for _, Entry in serde.decode("json", fs.readFile(Root .. "/" .. File)).Tiles do
				Grids[Entry.Column .. ":" .. Entry.Row] = Entry.Grid
			end
		end
	end
	local Tiles = Load("TileMath").Plan(Startup)
	local Water, Colors, Appearance = Load("WaterData"), Load("WaterColorLookup"), Load("SurfaceAppearance")
	local function Checkpoint() end
	local PrepareStarted = os.clock()
	for _, Tile in Tiles do
		local G = assert(Grids[Tile.Column .. ":" .. Tile.Row])
		Colors.AddGrid(LakeSeeds, Tile, G, Water.ForTile(Manifest.Water, Tile, 0), Checkpoint, Appearance.Sample)
		Data.Collect(Prototype, StreamSeeds, G, Checkpoint, StreamConfidence)
	end
	local LakeColors = Colors.Build(LakeSeeds, Checkpoint)
	local OriginalLakeColors = LakeColors
	local NodeColors, NetworkDiagnostics
	local Radius = Startup.RegionRadiusMeters
	NodeColors, LakeColors, NetworkDiagnostics = Load("WaterNetworkColors").Build(Prototype, StreamSeeds, StreamConfidence,
		Water.ForTile(Manifest.Water, {MinX = 0, MinZ = 0, Size = Radius * 2}, Radius), LakeColors, Checkpoint)
	for Body, Tree in OriginalLakeColors do assert(Tree == LakeColors[Body], "Satellite lake colors changed") end
	print(string.format("NETWORK: %d lakes inherited stream colors; original satellite lake lookups preserved", NetworkDiagnostics.InheritedLakes))
	for _, Body in NetworkDiagnostics.InheritedBodies do print("Inherited lake:", Manifest.Water.Bodies[Body].Id) end
	local PrepareMilliseconds = (os.clock() - PrepareStarted) * 1000
	local DirectNodes = 0; for _ in StreamSeeds do DirectNodes += 1 end
	local ColoredNodes = 0; for _, Color in NodeColors do if Color ~= Rules.PaletteColor("Water") then ColoredNodes += 1 end end
	if Previous then
		local PreviousColors = Data.Colors(Previous, StreamSeeds, Water.ForTile(Manifest.Water, {MinX = 0, MinZ = 0, Size = 8000}, 8000), LakeColors, Checkpoint)
		local NewlyColored = 0
		for Index = 1, Previous.VisibleNodeCount or #Previous.Nodes do
			if PreviousColors[Index] == Rules.PaletteColor("Water") and NodeColors[Index] ~= PreviousColors[Index] then NewlyColored += 1 end
		end
		if Startup.RegionRadiusMeters == 5000 then assert(NewlyColored > 0, "Real mapped tunnels should restore color connectivity") end
		for _, Tile in Tiles do
			local Before, After = Data.ForTile(Previous, Tile, NodeColors), Data.ForTile(Prototype, Tile, NodeColors)
			assert(serde.encode("json", Before) == serde.encode("json", After), "Underground connections changed visible ribbon geometry")
		end
		print(string.format("TUNNELS: %d hidden links, %d formerly blue visible nodes now receive color; surface segments unchanged", #Prototype.Connections, NewlyColored))
	end
	local Shared = {}
	for _, Name in {"WaterData", "Resolution", "AppearanceData", "WaterColorLookup", "SurfaceAppearance", "StreamData", "WaterNetworkColors"} do Shared[Name] = Load(Name) end
	-- The provider's grid validator delegates height/halo checks to TileProvider.
	local LocalTileProvider = luau.load(fs.readFile("ServerScriptService/EarthServer/TileProvider.luau"), {environment = {
		game = {GetService = function() return {WaitForChild = function() return {Types = {}} end} end},
		require = function(Value) return Value end,
	}})()
	local Provider = luau.load(fs.readFile("ServerScriptService/EarthServer/HttpTileProvider.luau"), {environment = {
		script = {Parent = {HttpJson = {}, HttpRegionJob = {}, HttpTileBatch = {}, TileProvider = LocalTileProvider}},
		require = function(Value) return Value end,
		game = {GetService = function() return {WaitForChild = function() return Shared end} end},
	}})()
	local Fetches = {}
	local Source = setmetatable({Settings = Startup, Grid = Manifest, Tiles = Tiles, Streams = Prototype,
		FetchGrid = function(_, Tile)
			Fetches[Tile.Id] = (Fetches[Tile.Id] or 0) + 1
			return Grids[Tile.Column .. ":" .. Tile.Row]
		end}, Provider)
	local ValidationSettings = table.clone(Startup); ValidationSettings.TileBatchSize = 1
	Source:Validate(Tiles, ValidationSettings)
	for _, Tile in Tiles do
		local Fetched = Source:GetTile(Tile, Checkpoint)
		Source:ValidateGrid(Tile, Fetched.Grid)
		assert(Fetched.Streams and Fetches[Tile.Id] == 1)
  for Body, Tree in Fetched.WaterColors or {} do
   assert(type(Body) == "string" and Tree == Source.WaterColors[tonumber(Body)], "Lake maps must use lossless Actor dictionary keys")
   assert(Colors.Sample(Fetched.WaterColors, tonumber(Body), Tree.Point.X, Tree.Point.Z) == Tree.Point.Color)
  end
	end
	assert(next(Source.PreparedGrids) == nil)
	assert(serde.encode("json", NodeColors) == serde.encode("json", Source.StreamColors), "Provider stream colors differ from the reference preparation")
	if PreviousPath == "--validate-only" then
		print("PASS cached source footprint, subset tile count/bounds, all tile grids, shared color preparation and cache release")
		return
	end
	local TotalTriangles = 0
	local TriangleCount, Parts, BaseMs, StreamMs, RibbonMs, BasePlants, StreamPlants, PlantMs, MaxRibbon = 0, 0, 0, 0, 0, 0, 0, 0, 0
	local Mesher, Foliage, Biome = Load("TerrainMesher"), Load("FoliagePlacement"), Load("BiomeRules").Resolve(46.498, 7.727)
	for _, Tile in Tiles do
		local TileData = {Tile = Tile, Grid = Grids[Tile.Column .. ":" .. Tile.Row],
			Water = Water.ForTile(Manifest.Water, Tile, Startup.ShorelineBlendMeters), WaterColors = LakeColors}
		local Started = os.clock()
		local Base = Mesher.Build(TileData, Startup, Checkpoint)
		BaseMs += (os.clock() - Started) * 1000
		TileData.Streams = Data.ForTile(Prototype, Tile, NodeColors)
		Started = os.clock()
		local New = Mesher.Build(TileData, Startup, Checkpoint)
		StreamMs += (os.clock() - Started) * 1000
		TotalTriangles += #New.Indices / 3 * 2 + (if New.StreamMesh then New.StreamMesh.SurfaceTriangleCount else 0)
		assert(serde.encode("json", Base.Positions) == serde.encode("json", New.Positions), "Streams changed collision terrain")
		assert(serde.encode("json", Base.Indices) == serde.encode("json", New.Indices))
		if New.StreamMesh then
			Parts += #Ribbons.Partition(New.StreamMesh, Checkpoint); TriangleCount += New.StreamMesh.SurfaceTriangleCount
			MaxRibbon = math.max(MaxRibbon, New.StreamMesh.SurfaceTriangleCount)
			RibbonMs += New.StreamComputeMilliseconds
		end
		local Baseline = Foliage.Plan(Base, Startup, Biome, Checkpoint)
		Started = os.clock()
		local Candidates, Ground = Foliage.Plan(New, Startup, Biome, Checkpoint)
		PlantMs += (os.clock() - Started) * 1000
		BasePlants += #Baseline; StreamPlants += #Candidates
		for _, Candidate in Candidates do assert(not Data.Near(TileData.Streams, Candidate[2], Candidate[4], 2)) end
		assert(#Ground == #Candidates)
	end
	assert(TriangleCount > 0 and Parts > 0 and StreamPlants <= BasePlants)
	assert(TotalTriangles <= Startup.MaxTriangles, "Full region exceeds runtime triangle budget")
	print("Total visual/collision/stream triangles:", TotalTriangles)
	print("Maximum stream triangles per tile:", MaxRibbon)
	print(string.format("REAL %dkm prototype: %d nodes (%d direct/%d colored), %d ribbons, %d extra triangles; prep %.1fms; ribbon compute %.1fms", Startup.RegionRadiusMeters / 1000, #Prototype.Nodes, DirectNodes, ColoredNodes, Parts, TriangleCount, PrepareMilliseconds, RibbonMs))
	print(string.format("Terrain compute baseline/streams %.1f/%.1fms; foliage candidates %d -> %d; foliage with streams %.1fms (local, no budget waits or Roblox baking)", BaseMs, StreamMs, BasePlants, StreamPlants, PlantMs))
end
