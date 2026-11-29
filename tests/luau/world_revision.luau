local fs, luau = require("@lune/fs"), require("@lune/luau")
local Resolution = luau.load(fs.readFile("ReplicatedStorage/EarthShared/Resolution.luau"))()
local Prepare = luau.load(fs.readFile("ServerScriptService/EarthServer/HttpRegionJob.luau"), {
	environment = {require = function(Value) return Value end, game = {GetService = function()
		return {WaitForChild = function() return {Resolution = Resolution} end}
	end}}
})().Prepare
local Id, Revision = string.rep("a", 64), string.rep("b", 64)
local Request = {LatitudeE6=46498000, LongitudeE6=7727000, RadiusMeters=2000, ElevationProvider="Auto", WaterMode="Lakes", AppearanceMode="Dual", ElevationSpacingMeters=60}
local Settings = {Latitude=46.498, Longitude=7.727, RegionRadiusMeters=2000, ElevationProvider="Auto", WaterMode="Lakes", AppearanceMode="Dual", SampleSpacingMeters=60, PreparationTimeoutSeconds=30, WorldRevisionId="", VersionedWorlds=true}
local Manifest = {Id=Id, Version=2, Pipeline="earth-appearance-v1", Request=Request, Provider="Copernicus", VerticalDatum="EGM2008", ElevationUnits="meters", FallbackReason=""}
local Biome = {Version=1, Id="alps-prototype", Tree="Pine", MaxTreeElevation=2100}
local World = {Schema=1, ReaderVersion=1, Recipe="surface-foliage-v1", FoliageRules="foliage-v1", Revision=Revision, BaseDataset=Id, Biome=Biome, Request=Request}
local Calls = {}
local Http = {}
function Http:Post(Path, Body)
	table.insert(Calls, Path)
	if Path == "/v3/resolve" then return {Revision=Revision} end
	if Path == "/v3/worlds" then assert(Body.DatasetId == Id and Body.ReaderVersion == 1); return World end
	assert(Path == "/v2/regions")
	return {Id=Id, Request=Request, State="Ready", ManifestId=Id}
end
function Http:Get(Path)
	table.insert(Calls, Path)
	if Path == "/v3/worlds/" .. Revision then return World end
	assert(Path == "/v2/datasets/" .. Id .. "/manifest.json")
	return table.clone(Manifest)
end
local Adapted = Prepare(Http, Settings, function() end)
assert(Adapted.WorldRevision == Revision and Adapted.Biome == Biome and #Calls == 3)
Settings.WorldRevisionId = Revision
Calls = {}
local Pinned = Prepare(Http, Settings, function() end)
assert(Pinned.WorldRevision == Revision and #Calls == 2 and Calls[1] == "/v3/worlds/" .. Revision)
Settings.WorldRevisionId, Settings.UseWorldHead = "", true
Calls = {}
assert(Prepare(Http, Settings, function() end).WorldRevision == Revision and #Calls == 3)
World.Request = table.clone(Request)
World.Request.WaterMode = nil
assert(not pcall(Prepare, Http, Settings, function() end))
World.Request = Request
World.Schema = 1
Settings.WorldRevisionId, Settings.UseWorldHead = Revision, false
Settings.RegionRadiusMeters, Settings.SourceRegionRadiusMeters = 10000, 20000
World.Request = table.clone(Request); World.Request.RadiusMeters = 20000
Calls = {}
assert(Prepare(Http, Settings, function() end).WorldRevision == Revision and #Calls == 2, "Pinned larger sources must use GET only")
World.Request.RadiusMeters = 5000
assert(not pcall(Prepare, Http, Settings, function() end), "A different source radius must be rejected")
World.Request = Request
Settings.RegionRadiusMeters, Settings.SourceRegionRadiusMeters = 2000, 0
World.Schema = 2
assert(not pcall(Prepare, Http, Settings, function() end))
print("PASS world reader: legacy adaptation, explicit pin, compatible head selection, request and schema rejection")
