--!strict

local Types = require(script.Parent.Types)
local Resolution = require(script.Parent.Resolution)

local Defaults: Types.Settings = table.freeze({
	CompactLogs                = true,
	FoliageEnabled              = false,
	FoliageForestPatch          = false,
	FoliageForestRegion         = false,
	FoliageFootprintStuds       = 8,
	VersionedWorlds             = false,
	WorldRevisionId            = "",
	SourceRegionRadiusMeters   = 0,
	UseWorldHead               = false,
	Provider                   = "Bundled",
	TileServiceUrl             = "",
	TileServiceMode            = "Rainier",
	TileServiceSecretName      = "EarthTerrainApiKey",
	Latitude                   = 46.8523,
	Longitude                  = -121.7603,
	ElevationProvider          = "Auto",
	PreparationTimeoutSeconds  = 1200,
	TileBatchSize              = 1,
	HttpTimeoutSeconds         = 30,
	HttpMaxAttempts            = 3,
	HttpRequestIntervalSeconds = 0.25,
	MaxResponseBytes           = 1048576,
	MaxTriangles               = 300000,
	StudsPerMeter              = 1,
	SampleSpacingMeters        = 30,
	Mesher                     = "Grid",
	TerrainSeed                = 1,
	FlatShading                = true,
	ChunkSizeMeters            = 960,
	RegionRadiusMeters         = 960,
	ElevationExaggeration      = 1,
	ElevationOriginMeters      = 3600,
	WorldOffsetX               = 0,
	WorldOffsetY               = 64,
	WorldOffsetZ               = 0,
	CollisionDepthMeters       = 30,
	CollisionFidelity          = "PreciseConvexDecomposition",
	RenderMode                 = "Grouped",
	AppearanceMode             = "Legacy",
	BudgetMilliseconds         = 1.5,
	ComputeBudgetMilliseconds  = 1.5,
	MaxChunks                  = 16,
	Executor                   = "Serial",
	WorkerCount                = 4,
	WorkerTimeoutSeconds       = 30,
	SpawnPlayers               = true,
	ShowDebug                  = true,
	ProfileBuild               = false,
	ProfileCompute             = false,
	WaterMode                  = "None",
	StreamMode                 = "None",
	StreamLayerId              = "99dfb6fd3f26d907fe3f6fa91ab341ccddcc606f941f66974f04f93076b3404b",
	ShorelineBlendMeters        = 120,
})

local Config = {Defaults = Defaults}

function Config.Resolve(Overrides: {[string]: any}?): Types.Settings
	local Settings: any = table.clone(Defaults)

	for Key, Value in Overrides or {} do
		assert(Defaults[Key] ~= nil, "Unknown terrain setting: " .. Key)
		assert(type(Value) == type(Defaults[Key]), "Wrong setting type: " .. Key)

		Settings[Key] = Value
	end

	for Key, Value in Settings do
		if type(Value) == "number" then
			assert(Value == Value and math.abs(Value) < math.huge, "Non-finite setting: " .. Key)
		end
	end

	for _, Key in {
		"StudsPerMeter",
		"SampleSpacingMeters",
		"ChunkSizeMeters",
		"RegionRadiusMeters",
		"ElevationExaggeration",
		"CollisionDepthMeters",
		"BudgetMilliseconds",
		"ComputeBudgetMilliseconds",
		"WorkerTimeoutSeconds",
		"HttpTimeoutSeconds",
		"HttpRequestIntervalSeconds",
		"MaxResponseBytes",
		"MaxTriangles",
	} do
		assert(Settings[Key] > 0, Key .. " must be positive")
	end

	local Segments = Settings.ChunkSizeMeters / Settings.SampleSpacingMeters
	assert(Settings.StreamMode == "None" or Settings.StreamMode == "Prototype", "Unknown stream mode")
	assert(Settings.StreamMode ~= "Prototype" or (table.find({2000, 5000, 10000, 20000}, Settings.RegionRadiusMeters) and Settings.Latitude == 46.498
		and Settings.Longitude == 7.727 and Settings.AppearanceMode == "Dual" and Settings.WaterMode == "Lakes"
		and Settings.Provider == "Http"), "Stream prototype requires a staged 2 km, 5 km, 10 km or 20 km Dual Alps region")
	assert(Settings.WorldRevisionId == "" or (#Settings.WorldRevisionId == 64 and string.match(Settings.WorldRevisionId, "^[a-f0-9]+$")), "Invalid pinned world revision")
	assert(Settings.SourceRegionRadiusMeters == 0 or (table.find({2000, 5000, 10000, 20000}, Settings.SourceRegionRadiusMeters)
		and Settings.SourceRegionRadiusMeters >= Settings.RegionRadiusMeters and Settings.WorldRevisionId ~= ""
		and Settings.Provider == "Http" and Settings.TileServiceMode == "OnDemand"), "Larger source reuse requires a compatible pinned on-demand world")
	assert(not Settings.FoliageEnabled or Settings.AppearanceMode == "Dual", "Foliage requires Dual terrain")
	assert(Settings.FoliageFootprintStuds > 0 and Settings.FoliageFootprintStuds <= 16, "Foliage footprint must be in (0,16] studs")
	assert(type(Settings.FoliageForestPatch)=="boolean", "FoliageForestPatch must be boolean")
	assert(type(Settings.FoliageForestRegion)=="boolean", "FoliageForestRegion must be boolean")
	assert(not Settings.VersionedWorlds or (Settings.Provider == "Http" and Settings.TileServiceMode == "OnDemand"), "World adapter requires on-demand terrain")
	assert(Settings.WorldRevisionId == "" or (Settings.Provider == "Http" and Settings.TileServiceMode == "OnDemand"), "Pinned revisions require the on-demand provider")
	assert(not Settings.UseWorldHead or (Settings.VersionedWorlds and Settings.WorldRevisionId == ""), "World-head selection requires versioned worlds without an explicit pin")

	assert(Segments >= 1 and Segments % 1 == 0, "Sample spacing must evenly divide the chunk footprint")
	assert(Settings.Mesher == "Grid" or Settings.Mesher == "Irregular", "Mesher must be Grid or Irregular")
	assert(Settings.Mesher ~= "Irregular" or Segments <= 32, "Irregular chunks support at most 32 segments per side")
	assert(Settings.TerrainSeed >= 0 and Settings.TerrainSeed < 2147483647 and Settings.TerrainSeed % 1 == 0,
		"TerrainSeed must be an integer from 0 to 2147483646")
	assert(2 * Segments * Segments + 8 * Segments + 2 <= 20000, "Chunk exceeds the mesh triangle budget")
	assert(Settings.ChunkSizeMeters * Settings.StudsPerMeter <= 2048, "Scaled chunk width exceeds 2048 studs")
	assert(Settings.Executor == "Serial" or Settings.Executor == "Actors", "Executor must be Serial or Actors")
	assert(Settings.CollisionFidelity == "PreciseConvexDecomposition" or Settings.CollisionFidelity == "Default",
		"CollisionFidelity must be PreciseConvexDecomposition or Default")
	assert(Settings.RenderMode == "Single" or Settings.RenderMode == "Grouped", "RenderMode must be Single or Grouped")
	assert(Settings.AppearanceMode == "Legacy" or Settings.AppearanceMode == "Dual", "AppearanceMode must be Legacy or Dual")
	if Settings.AppearanceMode == "Dual" then
		assert(Settings.Provider == "Http" and Settings.TileServiceMode == "OnDemand",
			"Dual terrain requires an on-demand HTTP region")
	end
	assert(Settings.Provider == "Bundled" or Settings.Provider == "Http", "Provider must be Bundled or Http")
	assert(Settings.WaterMode == "None" or Settings.WaterMode == "Lakes", "WaterMode must be None or Lakes")
	assert(Settings.ShorelineBlendMeters >= 0 and Settings.ShorelineBlendMeters <= 240,
		"ShorelineBlendMeters must be between 0 (disabled) and 240 meters")
	if Settings.WaterMode == "Lakes" then
		assert(Settings.Provider == "Http" and Settings.TileServiceMode == "OnDemand",
			"Lakes require an on-demand HTTP region")
	end
	assert(Settings.TileBatchSize == 1 or Settings.TileBatchSize == 2, "TileBatchSize must be 1 or 2")
	assert(Settings.TileServiceMode == "Rainier" or Settings.TileServiceMode == "OnDemand",
		"TileServiceMode must be Rainier or OnDemand")
	assert(table.find({"Auto", "USGS", "Copernicus"}, Settings.ElevationProvider), "Unknown elevation provider")
	assert(Settings.PreparationTimeoutSeconds >= 30 and Settings.PreparationTimeoutSeconds <= 1800,
		"Preparation timeout must be between 30 and 1800 seconds")
	assert(math.abs(Settings.Latitude) < 75 and math.abs(Settings.Longitude) < 180, "Unsupported geographic origin")
	if Settings.Provider == "Http" then
		local Spacing = Resolution.ElevationSpacing(Settings.SampleSpacingMeters)
		assert(Settings.ChunkSizeMeters == 1920, "HTTP terrain uses 1920 m chunks")
		assert(Settings.TileServiceMode == "OnDemand" or Spacing == 120,
			"60 m resolution requires the on-demand service; the static Rainier export provides 120 m data")
	end
	if Settings.Provider == "Http" and Settings.TileServiceMode == "OnDemand" then
		assert(Settings.TileServiceSecretName ~= "", "On-demand terrain requires a server-side secret")
		assert(table.find({2000, 5000, 10000, 20000}, Settings.RegionRadiusMeters), "Unsupported on-demand radius")
		assert(Settings.TileBatchSize == 2, "On-demand terrain uses 2x2 packs")
		local Halo = Resolution.ElevationSpacing(Settings.SampleSpacingMeters) * 1.5
		local DeltaLatitude = math.deg((math.ceil(Settings.RegionRadiusMeters / 1920) * 1920 + Halo) / 6378137)
		local DeltaLongitude = DeltaLatitude / math.cos(math.rad(Settings.Latitude))
		assert(math.abs(Settings.Latitude) + DeltaLatitude < 75 and math.abs(Settings.Longitude) + DeltaLongitude < 180,
			"The full region and halo must stay away from poles and the antimeridian")
	end
	assert(Settings.HttpTimeoutSeconds <= 30 and Settings.HttpTimeoutSeconds % 1 == 0,
		"HTTP timeout must be a whole number of seconds, at most 30")
	assert(Settings.HttpRequestIntervalSeconds >= 0.25, "Reserve HTTP capacity for other game systems")
	assert(Settings.MaxResponseBytes <= 1048576, "Terrain responses must fit the 1 MiB payload budget")
	local TriangleLimit = if Settings.RegionRadiusMeters == 20000 and Settings.StreamMode == "Prototype" then 3000000 else 2000000
	assert(Settings.MaxTriangles <= TriangleLimit, "Terrain test exceeds its planned triangle budget")
	assert(Settings.HttpMaxAttempts >= 1 and Settings.HttpMaxAttempts <= 5
		and Settings.HttpMaxAttempts % 1 == 0, "HttpMaxAttempts must be an integer from 1 to 5")

	assert(
		Settings.WorkerCount >= 1 and Settings.WorkerCount <= 4 and Settings.WorkerCount % 1 == 0,
		"WorkerCount must be an integer from 1 to 4"
	)

	assert(
		Settings.MaxChunks >= 1 and Settings.MaxChunks <= 512 and Settings.MaxChunks % 1 == 0,
		"MaxChunks must be an integer from 1 to 512"
	)

	assert(Settings.BudgetMilliseconds <= 8, "Keep the incremental budget at or below 8 ms")
	assert(Settings.ComputeBudgetMilliseconds <= 8, "Keep the compute budget at or below 8 ms")

	return table.freeze(Settings)
end

return table.freeze(Config)
