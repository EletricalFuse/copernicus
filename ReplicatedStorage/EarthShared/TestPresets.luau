--!strict

local Config = require(script.Parent.Config)

local TestPresets = {
	InitialRadiusMeters = 20000,
	TargetRadiusMeters  = 20000,
	Stages              = table.freeze({2000, 5000, 10000, 20000}),
	StreamTest          = table.freeze({Enabled = true, LayerId5km = "34b07eb7fa723e84071828f994e9ad2517dd74c563a31976558baa34fed75475",
		LayerId20km = "2d6afd57b0d95ab15e3faec0b9855519d261312f718cfe5d33fe37bd4cf69e28",
		LayerId10km = "fc48cd04937b3366f70585585f30768eae6b77bd56c8754522b6920eaefb1852"}),
	MaterialTest        = table.freeze({
		Enabled             = true,
		RadiusMeters        = 20000,
		RenderMode          = "Grouped",
		Executor            = "Actors",
		WorkerCount         = 4,
		SampleSpacingMeters = 60,
		AppearanceMode      = "Dual",
		FoliageEnabled      = true,
		VersionedWorlds     = true,
	}),
	WaterTest           = table.freeze({
		Enabled             = true,
		ServiceUrl          = "https://copernicus-terrain-ondemand.darkm4tt3rl0v3r.workers.dev",
		Latitude            = 46.498,
		Longitude           = 7.727,
		RadiusMeters        = 20000,
		ElevationProvider   = "Auto",
		ShorelineBlendMeters = 120,
		SampleSpacingMeters = 120,
	}),
	OnDemand            = table.freeze({
		Enabled             = true,
		ServiceUrl          = "https://copernicus-terrain-ondemand.darkm4tt3rl0v3r.workers.dev",
		Latitude            = 46.0207,
		Longitude           = 7.7491,
		RadiusMeters        = 20000,
		ElevationProvider   = "Auto",
		RenderMode          = "Single",
		SampleSpacingMeters = 120,
	}),
}

function TestPresets.Get(RadiusMeters: number?, RenderMode: string?, SampleSpacingMeters: number?)
	local Radius = RadiusMeters or TestPresets.InitialRadiusMeters
	assert(table.find(TestPresets.Stages, Radius), "Choose a test radius of 2000, 5000, 10000, or 20000 meters")

	return Config.Resolve({
		Provider                  = "Http",
		TileServiceUrl            = "https://copernicus-elevation-test.darkm4tt3rl0v3r.workers.dev",
		TileBatchSize             = 2,
		RegionRadiusMeters        = Radius,
		StudsPerMeter             = 0.2,
		SampleSpacingMeters       = SampleSpacingMeters or 120,
		Mesher                    = "Irregular",
		TerrainSeed               = 1,
		ChunkSizeMeters           = 1920,
		ElevationExaggeration     = 1,
		ElevationOriginMeters     = 0,
		MaxChunks                 = 512,
		FlatShading               = true,
		CollisionFidelity         = "Default",
		RenderMode                = RenderMode or "Single",
		BudgetMilliseconds        = 1.5,
		ComputeBudgetMilliseconds = 3,
		ProfileBuild              = true,
		ProfileCompute            = true,
	})
end

function TestPresets.GetOnDemand(
	ServiceUrl: string,
	Latitude: number,
	Longitude: number,
	RadiusMeters: number?,
	ElevationProvider: string?,
	RenderMode: string?,
	SampleSpacingMeters: number?
)
	local Settings = table.clone(TestPresets.Get(RadiusMeters or 2000, RenderMode or Config.Defaults.RenderMode))
	Settings.TileServiceMode = "OnDemand"
	Settings.TileServiceUrl = ServiceUrl
	Settings.Latitude = Latitude
	Settings.Longitude = Longitude
	Settings.ElevationProvider = ElevationProvider or "Auto"
	Settings.SampleSpacingMeters = SampleSpacingMeters or 120
	return Config.Resolve(Settings)
end

function TestPresets.GetMaterials(RenderMode: string?, SampleSpacingMeters: number?, AppearanceMode: string?, RadiusMeters: number?)
	local Water = TestPresets.WaterTest
	local Radius = RadiusMeters or 2000
	local Settings = table.clone(TestPresets.GetOnDemand(
		Water.ServiceUrl, Water.Latitude, Water.Longitude, Radius, Water.ElevationProvider, RenderMode, SampleSpacingMeters
	))
	if Radius > 2000 then Settings.MaxTriangles = 2000000 end
	Settings.WaterMode = "Lakes"
	Settings.ShorelineBlendMeters = Water.ShorelineBlendMeters
	Settings.RenderMode = RenderMode or Config.Defaults.RenderMode
	Settings.AppearanceMode = AppearanceMode or Config.Defaults.AppearanceMode
	Settings.FoliageEnabled = TestPresets.MaterialTest.FoliageEnabled and Settings.AppearanceMode == "Dual"
	Settings.VersionedWorlds = TestPresets.MaterialTest.VersionedWorlds
	return Config.Resolve(Settings)
end

function TestPresets.GetStartup()
	if TestPresets.MaterialTest.Enabled then
		local Settings = table.clone(TestPresets.GetMaterials(
			TestPresets.MaterialTest.RenderMode, TestPresets.MaterialTest.SampleSpacingMeters, TestPresets.MaterialTest.AppearanceMode, TestPresets.MaterialTest.RadiusMeters
		))
		Settings.Executor = TestPresets.MaterialTest.Executor
		Settings.WorkerCount = TestPresets.MaterialTest.WorkerCount
		Settings.FoliageForestPatch = false
		Settings.FoliageForestRegion = true
		Settings.StreamMode = if TestPresets.StreamTest.Enabled then "Prototype" else "None"
		if Settings.RegionRadiusMeters == 5000 then Settings.StreamLayerId = TestPresets.StreamTest.LayerId5km end
		if Settings.RegionRadiusMeters == 10000 then Settings.StreamLayerId = TestPresets.StreamTest.LayerId10km end
		if Settings.RegionRadiusMeters == 20000 then
			Settings.StreamLayerId = TestPresets.StreamTest.LayerId20km
			if Settings.StreamMode == "Prototype" then Settings.MaxTriangles = 3000000 end
		end
		if Settings.RegionRadiusMeters >= 10000 then
			Settings.SourceRegionRadiusMeters = 20000
			Settings.WorldRevisionId = "5cc2ddb90728d953d24ce369385c500e73594f05cb1adfc20b22ca77a612d3ae"
		end
		return Config.Resolve(Settings)
	end
	local Water = TestPresets.WaterTest
	if Water.Enabled then
		local Settings = table.clone(TestPresets.GetOnDemand(
			Water.ServiceUrl, Water.Latitude, Water.Longitude, Water.RadiusMeters,
			Water.ElevationProvider, nil, Water.SampleSpacingMeters
		))
		Settings.WaterMode = "Lakes"
		Settings.ShorelineBlendMeters = Water.ShorelineBlendMeters
		return Config.Resolve(Settings)
	end
	local OnDemand = TestPresets.OnDemand
	if OnDemand.Enabled then
		return TestPresets.GetOnDemand(
			OnDemand.ServiceUrl, OnDemand.Latitude, OnDemand.Longitude,
			OnDemand.RadiusMeters, OnDemand.ElevationProvider, OnDemand.RenderMode, OnDemand.SampleSpacingMeters
		)
	end
	return TestPresets.Get()
end

return table.freeze(TestPresets)
