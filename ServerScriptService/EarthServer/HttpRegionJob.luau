--!strict

local Resolution = require(game:GetService("ReplicatedStorage"):WaitForChild("EarthShared").Resolution)

local HttpRegionJob = {}

local function IsId(Value)
	return type(Value) == "string" and #Value == 64 and string.match(Value, "^[a-f0-9]+$") ~= nil
end

local function RequestSpacing(Request)
	return if Request.ElevationSpacingMeters == nil then Resolution.DefaultSpacing else Request.ElevationSpacingMeters
end

function HttpRegionJob.Prepare(Http, Settings, Checkpoint, Progress)
	local Request = {
		LatitudeE6        = math.round(Settings.Latitude * 1000000),
		LongitudeE6       = math.round(Settings.Longitude * 1000000),
		RadiusMeters      = if (Settings.SourceRegionRadiusMeters or 0) > 0 then Settings.SourceRegionRadiusMeters else Settings.RegionRadiusMeters,
		ElevationProvider = Settings.ElevationProvider,
	}
	if Settings.WaterMode == "Lakes" then Request.WaterMode = "Lakes" end
	local Spacing = Resolution.ElevationSpacing(Settings.SampleSpacingMeters)
	if Spacing ~= Resolution.DefaultSpacing then Request.ElevationSpacingMeters = Spacing end
	if Settings.AppearanceMode == "Dual" then Request.AppearanceMode = "Dual" end
	local Pipeline = if Request.AppearanceMode then "earth-appearance-v1"
		else if Request.WaterMode then "earth-lakes-v1" else "earth-elevation-v2-1"
	local Started = os.clock()
	local Deadline = Started + Settings.PreparationTimeoutSeconds
	local Revision = Settings.WorldRevisionId or ""
	if Settings.UseWorldHead then
		local Head = Http:Post("/v3/resolve", {Request = Request, ReaderVersion = 1}, Checkpoint, Deadline)
		Revision = Head.Revision or ""
	end
	if Revision ~= "" then
		assert(IsId(Revision), "Invalid resolved world revision")
		local World = Http:Get("/v3/worlds/" .. Revision, Checkpoint, false, Deadline)
		assert(World.Schema == 1 and World.ReaderVersion == 1 and World.Recipe == "surface-foliage-v1" and World.FoliageRules == "foliage-v1", "Unsupported pinned world revision")
		for Key, Value in Request do assert(World.Request[Key] == Value, "Pinned world belongs to different settings") end
		for Key, Value in World.Request do assert(Request[Key] == Value, "Pinned world includes unexpected settings") end
		assert(IsId(World.BaseDataset), "Invalid world base dataset")
		local Path = "/v2/datasets/" .. World.BaseDataset
		local Manifest = Http:Get(Path .. "/manifest.json", Checkpoint, false, Deadline)
		assert(Manifest.Id == World.BaseDataset and Manifest.Version == 2 and Manifest.Pipeline == Pipeline, "Pinned world base mismatch")
		Manifest.WorldRevision = Revision
		Manifest.Biome = World.Biome
		return Manifest, Path, (os.clock() - Started) * 1000
	end
	local Job = Http:Post("/v2/regions", Request, Checkpoint, Deadline)
	local JobId = Job.Id
	assert(IsId(JobId), "Invalid terrain preparation job ID")

	while true do
		Checkpoint()
		assert(os.clock() < Deadline, "Terrain preparation timed out; the shared backend job may still finish")
		assert(Job.Id == JobId and type(Job.Request) == "table", "Terrain preparation job changed")
		assert(RequestSpacing(Job.Request) == Spacing, "Preparation job resolution mismatch")
		assert(Job.Request.AppearanceMode == Request.AppearanceMode, "Preparation job appearance mismatch")
		for Key, Value in Request do
			assert(Job.Request[Key] == Value, "Preparation job belongs to a different region")
		end
		if Progress then
			Progress(Job.State, JobId, (os.clock() - Started) * 1000, Http)
		end
		if Job.State == "Failed" then
			error("Terrain preparation failed: " .. string.sub(tostring(Job.Error), 1, 200), 0)
		end
		if Job.State == "Ready" then
			assert(IsId(Job.ManifestId), "Invalid prepared dataset ID")
			local Path = "/v2/datasets/" .. Job.ManifestId
			local Manifest = Http:Get(Path .. "/manifest.json", Checkpoint, false, Deadline)
			assert(Manifest.Id == Job.ManifestId and Manifest.Version == 2 and Manifest.Pipeline == Pipeline,
				"Prepared manifest identity mismatch")
			assert(type(Manifest.Request) == "table", "Missing prepared request identity")
			assert(RequestSpacing(Manifest.Request) == Spacing, "Prepared manifest resolution mismatch")
			assert(Manifest.Request.AppearanceMode == Request.AppearanceMode, "Prepared manifest appearance mismatch")
			for Key, Value in Request do
				assert(Manifest.Request[Key] == Value, "Manifest belongs to a different prepared region")
			end
			assert(table.find({"USGS", "Copernicus"}, Manifest.Provider), "Unknown prepared elevation provider")
			assert(Settings.ElevationProvider == "Auto" or Manifest.Provider == Settings.ElevationProvider,
				"Explicit elevation provider unexpectedly changed")
			assert(type(Manifest.VerticalDatum) == "string" and Manifest.ElevationUnits == "meters"
				and type(Manifest.FallbackReason) == "string", "Missing prepared elevation provenance")
			if Settings.VersionedWorlds then
				local World = Http:Post("/v3/worlds", {DatasetId = Manifest.Id, ReaderVersion = 1}, Checkpoint, Deadline)
				assert(IsId(World.Revision) and World.BaseDataset == Manifest.Id and World.Schema == 1 and World.FoliageRules == "foliage-v1", "Invalid world revision adapter")
				Manifest.WorldRevision = World.Revision
				Manifest.Biome = World.Biome
			end
			return Manifest, Path, (os.clock() - Started) * 1000
		end
		assert(Job.State == "Queued" or Job.State == "Preparing", "Unknown terrain preparation state")
		local NextPoll = math.min(Deadline, os.clock() + 3)
		while os.clock() < NextPoll do
			Checkpoint(true)
		end
		Checkpoint()
		assert(os.clock() < Deadline, "Terrain preparation timed out; the shared backend job may still finish")
		Job = Http:Get("/v2/jobs/" .. JobId, Checkpoint, false, Deadline)
	end
end

return table.freeze(HttpRegionJob)
