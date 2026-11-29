--!strict

local FileSystem = require("@lune/fs")
local Luau = require("@lune/luau")
local Serde = require("@lune/serde")
local Process = require("@lune/process")

local Modules = {}
local Parent = setmetatable({}, {__index = function(_, Name) return Name end})
local Load
Load = function(Name)
	if Modules[Name] then return Modules[Name] end
	Modules[Name] = Luau.load(FileSystem.readFile("ReplicatedStorage/EarthShared/" .. Name .. ".luau"), {
		debugName   = Name,
		environment = {script = {Parent = Parent}, require = Load},
	})()
	return Modules[Name]
end

local function Equal(First, Second)
	if type(First) ~= "table" then return First == Second end
	if type(Second) ~= "table" then return false end
	for Key, Value in First do if not Equal(Value, Second[Key]) then return false end end
	for Key in Second do if First[Key] == nil then return false end end
	return true
end

local Config = Load("Config")
local Presets = Load("TestPresets")
local Rules = Load("AppearanceRules")
local Appearance = Load("SurfaceAppearance")
local DataRules = Load("AppearanceData")
local TileMath = Load("TileMath")
local Mesher = Load("TerrainMesher")
local WaterData = Load("WaterData")
local Groups = Load("MaterialGroups")

assert(Config.Resolve().AppearanceMode == "Legacy")
local Settings = Presets.GetMaterials("Grouped", 60, "Dual")
assert(Settings.AppearanceMode == "Dual" and #TileMath.Plan(Settings) == 12)
assert(not pcall(Config.Resolve, {AppearanceMode = "Dual"}))
for _, Value in {true, "RGB", "dual", 1} do assert(not pcall(Config.Resolve, {AppearanceMode = Value})) end
local TooLarge = table.clone(Settings)
TooLarge.WaterMode, TooLarge.RegionRadiusMeters = "None", 3000
assert(not pcall(Config.Resolve, TooLarge))
local Legacy = table.clone(Settings)
Legacy.AppearanceMode = "Legacy"
local Tile = TileMath.Plan(Settings)[1]
assert(TileMath.CacheKey("same", Tile, Settings) ~= TileMath.CacheKey("same", Tile, Legacy))
assert(string.find(TileMath.CacheKey("same", Tile, Settings), "/appearance-v3", 1, true))
local Single = table.clone(Settings)
Single.RenderMode = "Single"
assert(TileMath.CacheKey("same", Tile, Settings) == TileMath.CacheKey("same", Tile, Single))

assert(Rules.Surface(70, 100, 0.5) == "Snow")
assert(Rules.Surface(60, 100, 0.5) == "Rock")
assert(Rules.Surface(60, 100, 1) == "Sand")
assert(Rules.Surface(50, 100, 1) == "Rock")
assert(Rules.Surface(10, 4500, 1) == "Grass")
assert(Rules.Surface(10, 100, 0.5) == "Rock")
assert(Rules.Surface(80, 100, 1) ~= "Water", "Raster water must not expand lake geometry")
assert(Rules.Surface(0, 4000, 1) == "Snow")

local Small = {MinX = -60, MinZ = -60, Spacing = 60, Width = 2, Height = 2,
	Appearance = {Classes = {10, 30, 60, 70}, Rgb = {0xFF0000, 0x0000FF, 0x00FF00, 0xFFFFFF}}}
DataRules.ValidateGrid(Small, "Dual")
local Class, Color = Appearance.Sample(Small, -30, -30)
assert(Class == 70 and Color == 0x808080)
Small.Appearance.Rgb[1] = -1
assert(select(2, Appearance.Sample(Small, -30, -30)) == -1)
assert(select(2, Appearance.Sample(Small, 0, 0)) == 0xFFFFFF)
Small.Appearance.Rgb[1] = 0
assert(select(2, Appearance.Sample(Small, -60, -60)) == 0)
for _, Value in {-2, 16777216, 1.1, math.huge} do
	Small.Appearance.Rgb[1] = Value
	assert(not pcall(DataRules.ValidateGrid, Small, "Dual"))
end
Small.Appearance.Rgb[1] = 0
Small.Appearance.Classes[1] = 42
assert(not pcall(DataRules.ValidateGrid, Small, "Dual"))
assert(not pcall(DataRules.ValidateGrid, Small, "Legacy"))
print("PASS independent material rules, fixed per-face color sampling, missing data, modes and cache isolation")

local WaterGrid = {MinX = 0, MinZ = 0, Spacing = 60, Width = 2, Height = 2,
	Appearance = {Classes = {80, 80, 80, 80}, Rgb = {0x102030, 0x304050, 0x506070, 0x708090}}}
assert(select(2, Appearance.Sample(WaterGrid, 30, 30, true)) == 0x405060)
WaterGrid.Appearance.Classes = {80, 10, 80, 30}
WaterGrid.Appearance.Rgb = {0x102030, 0xFF0000, 0x506070, 0x00FF00}
assert(select(2, Appearance.Sample(WaterGrid, 30, 30, true)) == 0x304050,
	"Shoreline land colors must not bleed into water")
assert(select(2, Appearance.Sample(WaterGrid, 45, 30, true)) == -1,
	"Insufficient water coverage must fall back")
WaterGrid.Appearance.Rgb[1] = -1
assert(select(2, Appearance.Sample(WaterGrid, 30, 30, true)) == -1)
assert(select(2, Appearance.Sample(WaterGrid, 0, 60, true)) == 0x506070)
WaterGrid.Appearance.Classes = {0, 0, 0, 0}
assert(select(2, Appearance.Sample(WaterGrid, 0, 60, true)) == -1)
print("PASS bilinear water RGB, shore exclusion, missing/classless imagery and exact grid edges")

local function Compare(Data, Options)
	local OldOptions = table.clone(Options)
	OldOptions.AppearanceMode = "Legacy"
	OldOptions.FoliageEnabled = false
	local Old = Mesher.Build(Data, Config.Resolve(OldOptions), function() end)
	local Phases, Checkpoints = {}, 0
	local New = Mesher.Build(Data, Options, function() Checkpoints += 1 end,
		{SetPhase = function(_, Name) Phases[Name] = true end})
	for _, Name in {"Positions", "Normals", "Colors", "Indices", "MinHeight", "MaxHeight", "SurfaceVertexCount",
		"SurfaceTriangleCount", "WaterTriangleCount", "FaceColors"} do
		assert(Equal(Old[Name], New[Name]), "Appearance altered geometry or the lake mask: " .. Name)
	end
	assert(Phases.Appearance and Checkpoints > 0 and #New.FaceRgb == #New.Indices / 3)
	assert(#New.FaceLandCover == #New.FaceRgb)
	local Counts = New.AppearanceCounts
	assert(Counts.ImageryFaces + Counts.PaletteFaces + Counts.MaskedWaterFaces == New.SurfaceTriangleCount)
	assert(Counts.MaskedWaterFaces == New.WaterTriangleCount)
	assert(Counts.WaterImageryFaces + Counts.WaterInterpolatedFaces + Counts.WaterPaletteFaces == New.WaterTriangleCount)
	for Face = 1, New.SurfaceTriangleCount do
		if Old.FaceSurfaces[Face] == "Water" then
			assert(New.FaceSurfaces[Face] == "Water" and New.FaceLandCover[Face] == 80)
		end
	end
	local Partitioned = Groups.Partition(New, function() end)
	local Triangles = 0
	for _, Group in Partitioned do
		Triangles += #Group.Mesh.Indices / 3
		assert(#Group.Mesh.FaceRgb == #Group.Mesh.Indices / 3 and #Group.Mesh.FaceLandCover == #Group.Mesh.FaceRgb)
	end
	assert(#Partitioned <= 5 and Triangles == #New.Indices / 3)
	local Repeated = Mesher.Build(Data, Options, function() end)
	assert(Equal(New, Repeated), "Appearance differs across identical sessions")
	local Interrupted = table.clone(New)
	assert(not pcall(Appearance.Apply, Interrupted, Data.Grid, function() error("cancelled") end))
	return New
end

for _, Spacing in {60, 120, 240} do
	for _, Mode in {"Grid", "Irregular"} do
		local Options = table.clone(Presets.GetMaterials("Grouped", Spacing, "Dual"))
		Options.Mesher = Mode
		Options = Config.Resolve(Options)
		local Step = math.min(Spacing, 120)
		local Width = 1920 / Step + 3
		local Grid = {Id = "synthetic", Latitude = 46.498, Longitude = 7.727, MinX = Tile.MinX - Step, MinZ = Tile.MinZ - Step,
			Spacing = Step, Width = Width, Height = Width, Heights = {}, Appearance = {Classes = {}, Rgb = {}}}
		for Index = 1, Width * Width do
			Grid.Heights[Index] = 1500 + (Index - 1) % Width * Step * 0.5
			Grid.Appearance.Classes[Index] = 60
			Grid.Appearance.Rgb[Index] = 0xBB4433
		end
		local Data = {Tile = Tile, Grid = Grid, Water = {{BodyIndex = 1, Height = 1550,
			MinX = 500, MaxX = 1300, MinZ = 500, MaxZ = 1300,
			Points = {{X = 500, Z = 500}, {X = 1300, Z = 500}, {X = 500, Z = 1300}}}}}
		local New = Compare(Data, Options)
		assert(New.AppearanceCounts.ImageryFaces > 0 and New.AppearanceCounts.MaskedWaterFaces > 0)
		assert(New.AppearanceCounts.WaterPaletteFaces == New.WaterTriangleCount,
			"Land imagery must not color an OSM lake")
		for Face = 1, New.SurfaceTriangleCount do
			if New.FaceSurfaces[Face] ~= "Water" then
				assert(New.FaceSurfaces[Face] == "Rock" and New.FaceRgb[Face] == 0xBB4433)
			end
		end
		Grid.Appearance.Classes = table.create(Width * Width, 80)
		Grid.Appearance.Rgb = table.create(Width * Width, 0x264859)
		New = Compare(Data, Options)
		assert(New.AppearanceCounts.WaterImageryFaces == New.WaterTriangleCount)
		for Face = 1, New.SurfaceTriangleCount do
			assert(New.FaceRgb[Face] == 0x264859)
		end
		Grid.Appearance.Classes = table.create(Width * Width, 0)
		Grid.Appearance.Rgb = table.create(Width * Width, -1)
		New = Compare(Data, Options)
		assert(New.AppearanceCounts.ImageryFaces == 0)
		assert(New.AppearanceCounts.WaterImageryFaces == 0)
		assert(New.AppearanceCounts.WaterPaletteFaces == New.WaterTriangleCount)
		assert(New.AppearanceCounts.PaletteFaces == New.SurfaceTriangleCount - New.WaterTriangleCount)
		assert(New.AppearanceCounts.ClassFallbackFaces == New.AppearanceCounts.PaletteFaces)
	end
end
print("PASS water imagery/fallback, unchanged 60/120/240 m wet geometry, deterministic colors and cancellation")

if Process.args[1] then
	local Bundle = Serde.decode("json", FileSystem.readFile(Process.args[1]))
	local Manifest = Bundle.Manifest
	DataRules.Validate(Manifest, "Dual")
	local Options = table.clone(Presets.GetMaterials("Grouped", Manifest.Spacing, "Dual"))
	Options.WaterMode = if Manifest.Water then "Lakes" else "None"
	Options = Config.Resolve(Options)
	local Tiles = {}
	for _, Planned in TileMath.Plan(Options) do Tiles[Planned.Column .. ":" .. Planned.Row] = Planned end
	local Count = 0
	for _, Pack in Bundle.Packs do
		for _, Entry in Pack.Tiles do
			local Planned = assert(Tiles[Entry.Column .. ":" .. Entry.Row])
			DataRules.ValidateGrid(Entry.Grid, "Dual")
			Compare({Tile = Planned, Grid = Entry.Grid, Water = WaterData.ForTile(Manifest.Water, Planned, Options.ShorelineBlendMeters)}, Options)
			Count += 1
		end
	end
	assert(Count == 12)
	print("PASS saved processor dual-channel bundle: all 12 meshes match legacy geometry")
end
