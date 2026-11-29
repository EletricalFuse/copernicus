--!strict

local FileSystem = require("@lune/fs")
local Luau = require("@lune/luau")
local Serde = require("@lune/serde")
local Task = require("@lune/task")
local Process = require("@lune/process")

local Modules = {}
local HttpHandler
local Studio = true
local Now = 0
local Http = {
	RequestAsync = function(_, Request) return HttpHandler(Request) end,
	JSONDecode   = function(_, Body) return Serde.decode("json", Body) end,
	JSONEncode   = function(_, Document) return Serde.encode("json", Document) end,
	GetSecret    = function(_, Name)
		assert(Name == "EarthTerrainApiKey")
		return {AddPrefix = function(_, Prefix) return Prefix .. "unit-test-secret" end}
	end,
}

local function Node(Path)
	return setmetatable({Path = Path}, {
		__index = function(_, Name)
			if Name == "WaitForChild" then
				return function(_, Child) return Node(Path .. "/" .. Child) end
			end
			if Name == "Parent" then
				return Node(string.match(Path, "^(.*)/[^/]+$") or "")
			end
			return Node(Path .. "/" .. Name)
		end,
	})
end

local LoadModule
LoadModule = function(Reference)
	local Path = if type(Reference) == "string" then Reference else Reference.Path .. ".luau"
	if Modules[Path] then
		return Modules[Path]
	end
	Modules[Path] = Luau.load(FileSystem.readFile(Path), {
		debugName   = Path,
		environment = {
			script  = Node(string.gsub(Path, "%.luau$", "")),
			require = LoadModule,
			os      = {clock = function() return Now end},
			task    = {spawn = function(Callback) Callback() end},
			game    = {
				GetService = function(_, Name)
					if Name == "HttpService" then return Http end
					if Name == "RunService" then return {IsStudio = function() return Studio end} end
					return Node(Name)
				end,
			},
		},
	})()
	return Modules[Path]
end

local Presets = LoadModule("ReplicatedStorage/EarthShared/TestPresets.luau")
local Config = LoadModule("ReplicatedStorage/EarthShared/Config.luau")
local TileMath = LoadModule("ReplicatedStorage/EarthShared/TileMath.luau")
local Mesher = LoadModule("ReplicatedStorage/EarthShared/TerrainMesher.luau")
local HttpJson = LoadModule("ServerScriptService/EarthServer/HttpJson.luau")
local Provider = LoadModule("ServerScriptService/EarthServer/HttpTileProvider.luau")
local SingleSettings = table.clone(Presets.Get(2000))
SingleSettings.TileBatchSize = 1
local Settings = Config.Resolve(SingleSettings)

local function Checkpoint()
	Now += 0.25
end

local function Response(Status, Document)
	return {StatusCode = Status, Headers = {}, Body = Serde.encode("json", Document)}
end

for Index, Radius in Presets.Stages do
	local Preset = Presets.Get(Radius)
	local Tiles = TileMath.Plan(Preset)
	assert(#Tiles == ({12, 32, 112, 384})[Index])
	assert(Preset.StudsPerMeter == 0.2 and Preset.SampleSpacingMeters == 120 and Preset.ChunkSizeMeters == 1920)
	assert(Preset.FlatShading and Preset.ElevationOriginMeters == 0)
	for _, Fidelity in {"PreciseConvexDecomposition", "Default"} do
		local Comparison = table.clone(Preset)
		Comparison.CollisionFidelity = Fidelity
		local ComparisonTiles = TileMath.Plan(Config.Resolve(Comparison))
		assert(#ComparisonTiles == #Tiles)
		for TileIndex, Tile in Tiles do
			assert(ComparisonTiles[TileIndex].Id == Tile.Id)
		end
	end
end
assert(Settings.RegionRadiusMeters == 2000)
assert(Presets.Get().RegionRadiusMeters == Presets.InitialRadiusMeters)
assert(Presets.GetStartup().TileServiceMode == (if Presets.OnDemand.Enabled or Presets.WaterTest.Enabled then "OnDemand" else "Rainier"))
assert(Config.Defaults.TileBatchSize == 1)
for _, Value in {0, 1.5, 3, "2"} do
	assert(not pcall(Config.Resolve, {TileBatchSize = Value}))
end
assert(not pcall(Presets.Get, 3000))
assert(not pcall(TileMath.Plan, Config.Resolve({RegionRadiusMeters = 20000, MaxChunks = 512, ChunkSizeMeters = 1920})))
print("PASS staged circular plans and triangle budgets")
print("PASS collision fidelity leaves all staged tile plans unchanged")

local Attempts = 0
HttpHandler = function(Request)
	Attempts += 1
	assert(Request.Timeout == 30 and Request.Method == "GET")
	return if Attempts == 1 then Response(503, {}) else Response(200, {Valid = true})
end
local Client = HttpJson.New(Settings)
assert(Client:Get("/test", Checkpoint).Valid and Attempts == 2 and Client.Retries == 1)

Attempts = 0
HttpHandler = function()
	Attempts += 1
	return Response(404, {})
end
assert(not pcall(Client.Get, Client, "/missing", Checkpoint) and Attempts == 1)

Attempts = 0
HttpHandler = function()
	Attempts += 1
	return if Attempts == 1 then Response(202, {}) else Response(200, {Ready = true})
end
assert(Client:Get("/preparing", Checkpoint, true).Ready and Attempts == 2)

HttpHandler = function() return {StatusCode = 200, Headers = {}, Body = string.rep("x", 1048577)} end
assert(not pcall(Client.Get, Client, "/too-large", Checkpoint))
HttpHandler = function() return {StatusCode = 200, Headers = {}, Body = "invalid-json"} end
assert(not pcall(Client.Get, Client, "/invalid", Checkpoint))
assert(not pcall(Client.Get, Client, "/cancel", function() error("cancelled") end))
local LoopbackSettings = Config.Resolve({TileServiceUrl = "http://127.0.0.1:8791"})
local HttpsSettings = Config.Resolve({TileServiceUrl = "https://terrain.example"})
assert(pcall(HttpJson.New, LoopbackSettings))
assert(pcall(HttpJson.New, HttpsSettings))
Studio = false
assert(not pcall(HttpJson.New, LoopbackSettings))
assert(pcall(HttpJson.New, HttpsSettings))
Studio = true
print("PASS HTTP retries, pending responses, payload validation, cancellation, and Studio-only loopback")

local Manifest = {
	Version         = 1,
	Id              = string.rep("a", 64),
	Name            = "Test",
	Attribution     = "Test",
	Latitude        = 46.8523,
	Longitude       = -121.7603,
	RadiusMeters    = 2000,
	ChunkSizeMeters = 1920,
	Spacing         = 120,
	MinX            = -3840,
	MinZ            = -3840,
	MaxX            = 3840,
	MaxZ            = 3840,
	MinElevation    = 3600,
	MaxElevation    = 4400,
	TileCount       = 12,
}
local Planned = TileMath.Plan(Settings)
local First = Planned[1]
local TileGrid = {
	Id           = Manifest.Id,
	Latitude     = Manifest.Latitude,
	Longitude    = Manifest.Longitude,
	MinX         = First.MinX - 120,
	MinZ         = First.MinZ - 120,
	Spacing      = 120,
	Width        = 19,
	Height       = 19,
	MinElevation = 4000,
	MaxElevation = 4000,
	Heights      = table.create(361, 4000),
}
HttpHandler = function(Request)
	return Response(200, if string.find(Request.Url, "manifest.json", 1, true) then Manifest else TileGrid)
end
local Checked = Provider.New(Settings, Checkpoint)
Checked:Validate(Planned, Settings)
assert(#Checked:GetTile(First, Checkpoint).Grid.Heights == 361)
for _, Change in {
	{Field = "Id", Value = string.rep("b", 64)},
	{Field = "MinX", Value = 0},
	{Field = "Width", Value = 18},
	{Field = "Spacing", Value = 30},
	{Field = "MinElevation", Value = 3900},
	{Field = "Heights", Value = {4000}},
} do
	local Previous = TileGrid[Change.Field]
	TileGrid[Change.Field] = Change.Value
	if Change.Field == "MinElevation" then
		TileGrid.Heights[1] = 3899
	end
	assert(not pcall(Checked.GetTile, Checked, First, Checkpoint), "Invalid tile was accepted: " .. Change.Field)
	TileGrid[Change.Field] = Previous
	TileGrid.Heights[1] = 4000
end
Manifest.Version = 2
assert(not pcall(Provider.New, Settings, Checkpoint))
Manifest.Version = 1
Manifest.Longitude = 0
assert(not pcall(Provider.New, Settings, Checkpoint))
print("PASS manifest identity, tile alignment, halo dimensions, and elevation validation")

Manifest.Longitude = -121.7603

local function Dataset(Radius)
	local Overrides = table.clone(Presets.Get(Radius))
	Overrides.TileBatchSize = 2
	local BatchSettings = Config.Resolve(Overrides)
	local Tiles = TileMath.Plan(BatchSettings)
	local Document = table.clone(Manifest)
	local Extent = math.ceil(Radius / 1920) * 1920
	Document.RadiusMeters = Radius
	Document.TileCount = #Tiles
	Document.MinX, Document.MinZ = -Extent, -Extent
	Document.MaxX, Document.MaxZ = Extent, Extent
	local function GridFor(Tile)
		local Grid = table.clone(TileGrid)
		Grid.MinX, Grid.MinZ = Tile.MinX - 120, Tile.MinZ - 120
		Grid.Heights = table.create(361, 4000)
		return Grid
	end
	local function Serve(Request)
		if string.find(Request.Url, "manifest.json", 1, true) then
			return Document
		end
		local Column, Row = string.match(Request.Url, "/packs/2/(%-?%d+)/(%-?%d+)%.json$")
		assert(Column and Row, "Batch mode requested a single tile")
		local Pack = {Version = 1, Size = 2, Id = Document.Id, Column = tonumber(Column), Row = tonumber(Row), Tiles = {}}
		for _, Tile in Tiles do
			if math.floor(Tile.Column / 2) == Pack.Column and math.floor(Tile.Row / 2) == Pack.Row then
				table.insert(Pack.Tiles, {Column = Tile.Column, Row = Tile.Row, Grid = GridFor(Tile)})
			end
		end
		assert(#Pack.Tiles > 0 and #Pack.Tiles <= 4)
		return Pack
	end
	return BatchSettings, Tiles, Serve
end

for Index, Radius in Presets.Stages do
	local BatchSettings, Tiles, Serve = Dataset(Radius)
	local Hits = {}
	HttpHandler = function(Request)
		Hits[Request.Url] = (Hits[Request.Url] or 0) + 1
		return Response(200, Serve(Request))
	end
	local Batched = Provider.New(BatchSettings, Checkpoint)
	assert(not pcall(Batched.GetTile, Batched, Tiles[1], Checkpoint))
	Batched:Validate(Tiles, BatchSettings)
	for _, Tile in Tiles do
		local Data = Batched:GetTile(Tile, Checkpoint)
		assert(Data.Tile == Tile and #Data.Grid.Heights == 361)
		assert(Data.Grid.MinX == Tile.MinX - 120 and Data.Grid.MinZ == Tile.MinZ - 120)
		local Cached = 0
		for _, Pack in Batched.Batch.Packs do
			for _ in Pack.Grids or {} do Cached += 1 end
		end
		assert(Cached <= #Tiles)
	end
	assert(Batched.Http.Requests == ({5, 13, 33, 113})[Index])
	for _, Count in Hits do assert(Count == 1) end
	for _, Pack in Batched.Batch.Packs do
		assert(Pack.State == "Ready" and next(Pack.Grids) == nil)
	end
	assert(not pcall(Batched.GetTile, Batched, Tiles[1], Checkpoint))
	assert(not pcall(Batched.GetTile, Batched, table.clone(Tiles[1]), Checkpoint))
end
print("PASS 2x2 packs cover all four stages once, negative coordinates, partial packs, and consumed cache release")

local BatchSettings, BatchTiles, Serve = Dataset(2000)
for Case, Corrupt in {
	function(Pack) Pack.Id = string.rep("b", 64) end,
	function(Pack) Pack.Version = 2 end,
	function(Pack) Pack.Size = 3 end,
	function(Pack) Pack.Column += 1 end,
	function(Pack) Pack.Row += 1 end,
	function(Pack) Pack.Tiles = nil end,
	function(Pack) table.remove(Pack.Tiles) end,
	function(Pack) table.insert(Pack.Tiles, Pack.Tiles[1]) end,
	function(Pack) Pack.Tiles[2] = Pack.Tiles[1] end,
	function(Pack) Pack.Tiles = {["1"] = Pack.Tiles[1], Extra = Pack.Tiles[2]} end,
	function(Pack) Pack.Tiles[2].Column += 99 end,
	function(Pack) Pack.Tiles[2].Column += 0.5 end,
	function(Pack) Pack.Tiles[2].Grid = nil end,
	function(Pack) Pack.Tiles[2].Grid.Id = string.rep("b", 64) end,
	function(Pack) Pack.Tiles[2].Grid.MinX += 120 end,
	function(Pack) Pack.Tiles[2].Grid.Spacing = 30 end,
	function(Pack) Pack.Tiles[2].Grid.Width = 18 end,
	function(Pack) Pack.Tiles[2].Grid.Heights[1] = 9999 end,
} do
	HttpHandler = function(Request)
		local Document = Serve(Request)
		if Document.Tiles then Corrupt(Document) end
		return Response(200, Document)
	end
	local Batched = Provider.New(BatchSettings, Checkpoint)
	Batched:Validate(BatchTiles, BatchSettings)
	assert(not pcall(Batched.GetTile, Batched, BatchTiles[1], Checkpoint), "Accepted corrupt pack case " .. Case)
	assert(Batched.Http.Requests == 2)
	for _, Pack in Batched.Batch.Packs do
		assert(Pack.Grids == nil)
	end
	assert(not pcall(Batched.GetTile, Batched, BatchTiles[1], Checkpoint))
	assert(Batched.Http.Requests == 2)
end
print("PASS malformed packs reject all members atomically without cache poisoning or single-tile fallback")

for _, Failure in {"missing", "oversized", "invalid-json", "cancelled"} do
	local Cancelled = false
	local function Guard()
		assert(not Cancelled, "cancelled")
		Checkpoint()
	end
	HttpHandler = function(Request)
		if string.find(Request.Url, "manifest.json", 1, true) then return Response(200, Serve(Request)) end
		if Failure == "missing" then return Response(404, {}) end
		if Failure == "oversized" then return {StatusCode = 200, Body = string.rep("x", 1048577), Headers = {}} end
		if Failure == "invalid-json" then return {StatusCode = 200, Body = "invalid", Headers = {}} end
		Cancelled = true
		return Response(200, Serve(Request))
	end
	local Batched = Provider.New(BatchSettings, Guard)
	Batched:Validate(BatchTiles, BatchSettings)
	assert(not pcall(Batched.GetTile, Batched, BatchTiles[1], Guard))
	assert(Batched.Http.Requests == 2)
	for _, Pack in Batched.Batch.Packs do assert(Pack.Grids == nil and Pack.State ~= "Loading") end
end
print("PASS pack HTTP failures, payload limits, invalid JSON, and cancellation fail safely")

for _, FailPack in {false, true} do
	local Attempts = 0
	HttpHandler = function(Request)
		local Document = Serve(Request)
		if Document.Tiles then
			Attempts += 1
			Task.wait(0.01)
			if FailPack then return Response(404, {}) end
			if Attempts == 1 then return Response(503, {}) end
		end
		return Response(200, Document)
	end
	local function YieldCheckpoint()
		Checkpoint()
		Task.wait()
	end
	local Batched = Provider.New(BatchSettings, YieldCheckpoint)
	Batched:Validate(BatchTiles, BatchSettings)
	local FirstTile = BatchTiles[1]
	local Expected, Finished = 0, 0
	local Errors = {}
	for _, Tile in BatchTiles do
		if math.floor(Tile.Column / 2) == math.floor(FirstTile.Column / 2)
			and math.floor(Tile.Row / 2) == math.floor(FirstTile.Row / 2) then
			Expected += 1
			Task.spawn(function()
				local Success, Data = pcall(Batched.GetTile, Batched, Tile, YieldCheckpoint)
				if Success == FailPack or (Success and Data.Tile ~= Tile) then table.insert(Errors, tostring(Data)) end
				Finished += 1
			end)
		end
	end
	local Deadline = os.clock() + 10
	while Finished < Expected and os.clock() < Deadline do Task.wait(0.01) end
	assert(Finished == Expected and #Errors == 0, table.concat(Errors, "\n"))
	assert(Attempts == (if FailPack then 1 else 2))
	assert(Batched.Http.Retries == (if FailPack then 0 else 1))
end
print("PASS concurrent consumers share one request/retry sequence and propagate pack failure without deadlock")

local DynamicSettings = Presets.GetOnDemand("https://terrain.example", 46.8523, -121.7603)
local DynamicManifest = table.clone(Manifest)
DynamicManifest.Version = 2
DynamicManifest.Pipeline = "earth-elevation-v2-1"
DynamicManifest.Provider = "USGS"
DynamicManifest.VerticalDatum = "Source-native"
DynamicManifest.ElevationUnits = "meters"
DynamicManifest.FallbackReason = ""
DynamicManifest.Request = {
	LatitudeE6        = 46852300,
	LongitudeE6       = -121760300,
	RadiusMeters      = 2000,
	ElevationProvider = "Auto",
}
local JobId = string.rep("d", 64)
local Polls = 0
local CancelPreparation = false
local function ServeDynamic(Request)
	assert(Request.Headers.Authorization == "Bearer unit-test-secret")
	if Request.Method == "POST" then
		local Body = Serde.decode("json", Request.Body)
		for Key, Value in DynamicManifest.Request do assert(Body[Key] == Value) end
		return Response(202, {Id = JobId, State = "Queued", Request = Body})
	end
	if string.find(Request.Url, "/v2/jobs/", 1, true) then
		Polls += 1
		return Response(200, {Id = JobId, State = "Ready", Request = DynamicManifest.Request, ManifestId = DynamicManifest.Id})
	end
	assert(string.find(Request.Url, "/v2/datasets/" .. DynamicManifest.Id, 1, true))
	return Response(200, DynamicManifest)
end
HttpHandler = ServeDynamic
local Prepared = Provider.New(DynamicSettings, Checkpoint)
assert(Prepared.Grid.Id == DynamicManifest.Id and Prepared.Http.Requests == 3 and Polls == 1)
assert(Prepared.PreparationMilliseconds > 0)
Prepared:Validate(TileMath.Plan(DynamicSettings), DynamicSettings)
for _, Change in {
	{Field = "Longitude", Value = 0},
	{Field = "Id", Value = string.rep("b", 64)},
	{Field = "Provider", Value = "Unknown"},
	{Field = "Pipeline", Value = "other"},
} do
	HttpHandler = function(Request)
		local Result = ServeDynamic(Request)
		if string.find(Request.Url, "manifest.json", 1, true) then
			local Document = table.clone(DynamicManifest)
			Document[Change.Field] = Change.Value
			return Response(200, Document)
		end
		return Result
	end
	assert(not pcall(Provider.New, DynamicSettings, Checkpoint), "Accepted invalid prepared " .. Change.Field)
end
for _, State in {"Failed", "Unexpected"} do
	HttpHandler = function()
		return Response(200, {Id = JobId, State = State, Error = "source unavailable", Request = DynamicManifest.Request})
	end
	assert(not pcall(Provider.New, DynamicSettings, Checkpoint))
end
local TimeoutSettings = table.clone(DynamicSettings)
TimeoutSettings.PreparationTimeoutSeconds = 30
HttpHandler = function()
	return Response(200, {Id = JobId, State = "Preparing", Request = DynamicManifest.Request})
end
local TimeoutStarted = Now
assert(not pcall(Provider.New, Config.Resolve(TimeoutSettings), Checkpoint))
assert(Now - TimeoutStarted < 32)
assert(not pcall(Provider.New, DynamicSettings, function()
	assert(not CancelPreparation, "cancelled")
	Checkpoint()
end, function() CancelPreparation = true end))
for _, Overrides in {{Latitude = 75}, {Longitude = 179.99999}, {ElevationProvider = "Unknown"},
	{PreparationTimeoutSeconds = 0}, {TileBatchSize = 1}} do
	local Invalid = table.clone(DynamicSettings)
	for Key, Value in Overrides do Invalid[Key] = Value end
	assert(not pcall(Config.Resolve, Invalid))
end
print("PASS on-demand job creation, polling, secret headers, identity checks, timeout, cancellation, and configuration bounds")

local WaterSettings = table.clone(DynamicSettings)
WaterSettings.WaterMode = "Lakes"
WaterSettings = Config.Resolve(WaterSettings)
DynamicManifest.Request.WaterMode = "Lakes"
DynamicManifest.Pipeline = "earth-lakes-v1"
DynamicManifest.Water = {
	Version = 1, Mode = "Lakes", Provider = "OpenStreetMap", VerticalDatum = DynamicManifest.VerticalDatum,
	Source = "Test", RetrievedUtc = "Test", Attribution = "OpenStreetMap contributors", HeightMethod = "Same DEM",
	SourceSha256 = string.rep("c", 64), GeometrySha256 = string.rep("e", 64), Skipped = {},
	Bodies = {{Id = "way/1", Height = DynamicManifest.MinElevation, SampleCount = 0, HeightSpreadMeters = 0,
		Triangles = {{10, 0, 110, 0, 10, 100}}}},
}
HttpHandler = ServeDynamic
local Wet = Provider.New(WaterSettings, Checkpoint)
local WetTiles = TileMath.Plan(WaterSettings)
Wet:Validate(WetTiles, WaterSettings)
assert(Wet.Grid.Water.Bodies[1].Id == "way/1" and Wet.Http.Requests == 3)
local ServeWetPack = select(3, Dataset(2000))
HttpHandler = function(Request)
	if string.find(Request.Url, "/packs/", 1, true) then return Response(200, ServeWetPack(Request)) end
	return ServeDynamic(Request)
end
local Neighbor
for _, Tile in WetTiles do
	if Tile.Column == -1 and Tile.Row == 0 then Neighbor = Tile; break end
end
local NeighborData = Wet:GetTile(assert(Neighbor), Checkpoint)
assert(#NeighborData.Water == 1 and NeighborData.Water[1].BodyIndex == 1)
assert(NeighborData.Water[1].Points[1].X == 1930 and Wet.Http.Requests == 4)
for _, Change in {"Missing", "Datum", "Coordinates", "Height"} do
	HttpHandler = function(Request)
		local Result = ServeDynamic(Request)
		if string.find(Request.Url, "manifest.json", 1, true) then
			local Document = Serde.decode("json", Serde.encode("json", DynamicManifest))
			if Change == "Missing" then Document.Water = nil
			elseif Change == "Datum" then Document.Water.VerticalDatum = "Other"
			elseif Change == "Coordinates" then Document.Water.Bodies[1].Triangles[1][1] = 10000
			else Document.Water.Bodies[1].Height = 10000 end
			return Response(200, Document)
		end
		return Result
	end
	assert(not pcall(Provider.New, WaterSettings, Checkpoint), "Accepted invalid water: " .. Change)
end
HttpHandler = ServeDynamic
assert(not pcall(Provider.New, DynamicSettings, Checkpoint), "Elevation request accepted a lake snapshot")
print("PASS lake request identity, manifest-only delivery, datum/geometry validation, and elevation-only isolation")

do
	local CacheKeys = {}
	for _, MeshSpacing in {240, 120, 60} do
		local Options = Presets.GetOnDemand("https://terrain.example", 46.8523, -121.7603, 2000, "Auto", "Grouped", MeshSpacing)
		local Tiles = TileMath.Plan(Options)
		local Spacing = math.min(MeshSpacing, 120)
		local Width = 1920 / Spacing + 3
		local Document = table.clone(DynamicManifest)
		Document.Water = nil
		Document.Pipeline = "earth-elevation-v2-1"
		Document.Spacing = Spacing
		Document.Id = string.rep(if Spacing == 60 then "f" else "a", 64)
		Document.Request = table.clone(DynamicManifest.Request)
		Document.Request.WaterMode = nil
		if Spacing == 60 then Document.Request.ElevationSpacingMeters = Spacing end
		local function Serve(Request)
			if Request.Method == "POST" then
				local Body = Serde.decode("json", Request.Body)
				for Key, Value in Document.Request do assert(Body[Key] == Value) end
				for Key, Value in Body do assert(Document.Request[Key] == Value) end
				return Response(200, {Id = JobId, State = "Ready", Request = Body, ManifestId = Document.Id})
			end
			if string.find(Request.Url, "manifest.json", 1, true) then return Response(200, Document) end
			local Column, Row = string.match(Request.Url, "/packs/2/(%-?%d+)/(%-?%d+)%.json$")
			assert(Column and Row)
			local Pack = {Version = 1, Size = 2, Id = Document.Id, Column = tonumber(Column), Row = tonumber(Row), Tiles = {}}
			for _, Tile in Tiles do
				if math.floor(Tile.Column / 2) == Pack.Column and math.floor(Tile.Row / 2) == Pack.Row then
					local Grid = table.clone(TileGrid)
					Grid.Id = Document.Id
					Grid.MinX, Grid.MinZ = Tile.MinX - Spacing, Tile.MinZ - Spacing
					Grid.Spacing, Grid.Width, Grid.Height = Spacing, Width, Width
					Grid.Heights = table.create(Width * Width, 4000)
					table.insert(Pack.Tiles, {Column = Tile.Column, Row = Tile.Row, Grid = Grid})
				end
			end
			return Response(200, Pack)
		end
		HttpHandler = Serve
		local Source = Provider.New(Options, Checkpoint)
		Source:Validate(Tiles, Options)
		local FirstData
		for _, Tile in Tiles do
			local Data = Source:GetTile(Tile, Checkpoint)
			assert(#Data.Grid.Heights == Width * Width)
			FirstData = FirstData or Data
		end
		assert(Source.Http.Requests == 6 and #Tiles == 12)
		for _, Mode in {"Grid", "Irregular"} do
			local MeshSettings = table.clone(Options)
			MeshSettings.Mesher = Mode
			local Mesh = Mesher.Build(FirstData, Config.Resolve(MeshSettings), function() end)
			assert(Mesh.SurfaceTriangleCount == 2 * (1920 / MeshSpacing) ^ 2)
			assert(#Mesh.Indices / 3 < 20000 and #Mesh.FaceSurfaces == #Mesh.Indices / 3)
		end
		CacheKeys[MeshSpacing] = TileMath.CacheKey("same-dataset", Tiles[1], Options)
		for _, Corruption in {"Job", "ManifestRequest", "ManifestSpacing", "TileSpacing", "TileWidth"} do
			HttpHandler = function(Request)
				local Result = Serve(Request)
				local Value = Serde.decode("json", Result.Body)
				local Opposite = if Spacing == 60 then 120 else 60
				if Corruption == "Job" and Request.Method == "POST" then Value.Request.ElevationSpacingMeters = Opposite end
				if string.find(Request.Url, "manifest.json", 1, true) then
					if Corruption == "ManifestRequest" then Value.Request.ElevationSpacingMeters = Opposite end
					if Corruption == "ManifestSpacing" then Value.Spacing = Opposite end
				end
				if string.find(Request.Url, "/packs/", 1, true) then
					if Corruption == "TileSpacing" then Value.Tiles[1].Grid.Spacing = Opposite end
					if Corruption == "TileWidth" then Value.Tiles[1].Grid.Width = 17 end
				end
				return Response(200, Value)
			end
			assert(not pcall(function()
				local Invalid = Provider.New(Options, Checkpoint)
				Invalid:Validate(Tiles, Options)
				Invalid:GetTile(Tiles[1], Checkpoint)
			end), "Accepted wrong resolution: " .. Corruption)
		end
		assert(Presets.GetMaterials("Single", MeshSpacing).SampleSpacingMeters == MeshSpacing)
	end
	assert(CacheKeys[60] ~= CacheKeys[120] and CacheKeys[120] ~= CacheKeys[240])
	local StartupSpacing = if Presets.MaterialTest.Enabled then Presets.MaterialTest.SampleSpacingMeters
		elseif Presets.WaterTest.Enabled then Presets.WaterTest.SampleSpacingMeters
		elseif Presets.OnDemand.Enabled then Presets.OnDemand.SampleSpacingMeters else 120
	assert(Presets.GetStartup().SampleSpacingMeters == StartupSpacing)
	assert(Presets.GetMaterials().SampleSpacingMeters == 120)
	assert(Presets.Get(2000, "Single", 240).SampleSpacingMeters == 240)
	assert(not pcall(Presets.Get, 2000, "Single", 60))
	for _, Spacing in {30, 90, 0, 480} do
		assert(not pcall(Presets.GetOnDemand, "https://terrain.example", 46, 7, 2000, "Auto", "Grouped", Spacing))
	end
	assert(not pcall(TileMath.Plan, Presets.GetOnDemand("https://terrain.example", 46, 7, 10000, "Auto", "Grouped", 60)))
	assert(#TileMath.Plan(Presets.GetOnDemand("https://terrain.example", 46, 7, 20000, "Auto", "Grouped", 240)) == 384)
	local Low = Presets.Get(2000, "Single", 240)
	HttpHandler = function(Request) return Response(200, select(3, Dataset(2000))(Request)) end
	local Legacy = Provider.New(Low, Checkpoint)
	local LowTiles = TileMath.Plan(Low)
	Legacy:Validate(LowTiles, Low)
	assert(Legacy:GetTile(LowTiles[1], Checkpoint).Grid.Spacing == 120)
end
print("PASS Low/Default/High requests, source grids, mesh density, cache isolation, legacy reuse, and unchanged triangle limits")

do
	local Options = table.clone(Presets.GetOnDemand("https://terrain.example", 46.8523, -121.7603, 2000, "Auto", "Grouped", 60))
	Options.AppearanceMode = "Dual"
	Options = Config.Resolve(Options)
	local Tiles = TileMath.Plan(Options)
	local Document = table.clone(DynamicManifest)
	Document.Water, Document.Spacing, Document.Pipeline = nil, 60, "earth-appearance-v1"
	Document.Request = table.clone(DynamicManifest.Request)
	Document.Request.WaterMode = nil
	Document.Request.ElevationSpacingMeters, Document.Request.AppearanceMode = 60, "Dual"
	Document.Appearance = {
		Version = 1, Mode = "Dual", LandCover = "ESA WorldCover 2021 v200", Imagery = "ESA WorldCover Sentinel-2 2021 RGBNIR v200",
		Attribution = "Test", ColorTransform = "Test", Sampling = "Test", MissingPolicy = "Test", RetrievedUtc = "Test",
		ClassSha256 = string.rep("c", 64), RgbSha256 = string.rep("d", 64), SampleCount = 17161,
		LandCoverValidSamples = 17161, ImageryValidSamples = 17161, PreparationMilliseconds = 10,
	}
	local function Serve(Request)
		if Request.Method == "POST" then
			local Body = Serde.decode("json", Request.Body)
			for Key, Value in Document.Request do assert(Body[Key] == Value) end
			for Key, Value in Body do assert(Document.Request[Key] == Value) end
			return Response(200, {Id = JobId, State = "Ready", Request = Body, ManifestId = Document.Id})
		end
		if string.find(Request.Url, "manifest.json", 1, true) then return Response(200, Document) end
		local Column, Row = string.match(Request.Url, "/packs/2/(%-?%d+)/(%-?%d+)%.json$")
		assert(Column and Row)
		local Pack = {Version = 1, Size = 2, Id = Document.Id, Column = tonumber(Column), Row = tonumber(Row), Tiles = {}}
		for _, Tile in Tiles do
			if math.floor(Tile.Column / 2) == Pack.Column and math.floor(Tile.Row / 2) == Pack.Row then
				local Grid = table.clone(TileGrid)
				Grid.Id, Grid.MinX, Grid.MinZ = Document.Id, Tile.MinX - 60, Tile.MinZ - 60
				Grid.Spacing, Grid.Width, Grid.Height = 60, 35, 35
				Grid.Heights = table.create(1225, 4000)
				Grid.Appearance = {Classes = table.create(1225, 70), Rgb = table.create(1225, 0xEEEEEE)}
				table.insert(Pack.Tiles, {Column = Tile.Column, Row = Tile.Row, Grid = Grid})
			end
		end
		return Response(200, Pack)
	end
	HttpHandler = Serve
	local Source = Provider.New(Options, Checkpoint)
	Source:Validate(Tiles, Options)
	for _, Tile in Tiles do
		local Data = Source:GetTile(Tile, Checkpoint)
		assert(Data.Grid.Appearance.Classes[1] == 70 and Data.Grid.Appearance.Rgb[1] == 0xEEEEEE)
	end
	assert(Source.Http.Requests == 6)
	for _, Corruption in {"Job", "Request", "Pipeline", "Missing", "Coverage", "Tile", "Class", "Rgb"} do
		HttpHandler = function(Request)
			local Value = Serde.decode("json", Serve(Request).Body)
			if Corruption == "Job" and Request.Method == "POST" then Value.Request.AppearanceMode = nil end
			if string.find(Request.Url, "manifest.json", 1, true) then
				if Corruption == "Request" then Value.Request.AppearanceMode = nil end
				if Corruption == "Pipeline" then Value.Pipeline = "earth-elevation-v2-1" end
				if Corruption == "Missing" then Value.Appearance = nil end
				if Corruption == "Coverage" then Value.Appearance.ImageryValidSamples = 0 end
			end
			if string.find(Request.Url, "/packs/", 1, true) then
				if Corruption == "Tile" then Value.Tiles[1].Grid.Appearance = nil end
				if Corruption == "Class" then Value.Tiles[1].Grid.Appearance.Classes[1] = 42 end
				if Corruption == "Rgb" then Value.Tiles[1].Grid.Appearance.Rgb[1] = -2 end
			end
			return Response(200, Value)
		end
		assert(not pcall(function()
			local Invalid = Provider.New(Options, Checkpoint)
			Invalid:Validate(Tiles, Options)
			Invalid:GetTile(Tiles[1], Checkpoint)
		end), "Accepted invalid appearance: " .. Corruption)
	end
end
print("PASS dual-channel HTTP request identity, provenance, packed arrays, six warm requests and corrupt-data rejection")

if not table.find(Process.args, "--live") and not table.find(Process.args, "--export") then
	print("Live/export check skipped; pass --live or --export for real terrain data")
	return
end

local LiveSettings = table.clone(Presets.Get(2000))
if table.find(Process.args, "--single") then LiveSettings.TileBatchSize = 1 end
local EndpointIndex = table.find(Process.args, "--endpoint")
if EndpointIndex then LiveSettings.TileServiceUrl = assert(Process.args[EndpointIndex + 1]) end
Settings = Config.Resolve(LiveSettings)
local Net = require("@lune/net")
HttpHandler = function(Request)
	if table.find(Process.args, "--export") then
		local Path = string.sub(Request.Url, #Settings.TileServiceUrl + 1)
		return {StatusCode = 200, Headers = {}, Body = FileSystem.readFile("dist/earth-cloudflare-packs/assets" .. Path)}
	end
	local Result = Net.request({url = Request.Url, method = Request.Method, headers = Request.Headers})
	return {StatusCode = Result.statusCode, Headers = Result.headers, Body = Result.body}
end
local function LiveCheckpoint()
	Now += 0.25
	Task.wait(0.01)
end
local Online = Provider.New(Settings, LiveCheckpoint)
local Tiles = TileMath.Plan(Settings)
Online:Validate(Tiles, Settings)
local Meshes = {}
local TriangleCount = 0
local LastYield = os.clock()
local function MeshCheckpoint()
	if os.clock() - LastYield >= 0.0015 then
		Task.wait()
		LastYield = os.clock()
	end
end

for _, Tile in Tiles do
	local Data = Online:GetTile(Tile, LiveCheckpoint)
	local Mesh = Mesher.Build(Data, Settings, MeshCheckpoint)
	assert(#Data.Grid.Heights == 361 and Mesh.SurfaceTriangleCount == 512)
	assert(Mesh.MinHeight >= Online.Grid.MinElevation - Settings.CollisionDepthMeters)
	assert((Mesh.MaxHeight - Mesh.MinHeight) * Settings.StudsPerMeter <= 2048)
	Meshes[Tile.Id] = Mesh
	TriangleCount += #Mesh.Indices / 3
end
local Left, Right = Meshes["-1:-1@1920"], Meshes["0:-1@1920"]
local Edge = {}
for Index = 1, Left.SurfaceVertexCount do
	local Point = Left.Positions[Index]
	if Point.X == 1920 then Edge[Point.Z] = Index end
end
local Matched = 0
for Index = 1, Right.SurfaceVertexCount do
	local Point = Right.Positions[Index]
	if Point.X == 0 then
		local LeftIndex = Edge[Point.Z]
		assert(LeftIndex and Left.Positions[LeftIndex].Y == Point.Y)
		for _, Axis in {"X", "Y", "Z"} do
			assert(Left.Normals[LeftIndex][Axis] == Right.Normals[Index][Axis])
		end
		Matched += 1
	end
end
assert(Matched == 17)
assert(TriangleCount == 7704)
assert(Online.Http.Requests == (if Settings.TileBatchSize == 2 then 5 else 13))
print(string.format("PASS 2 km USGS data (%s, batch %dx%d): %d tiles, %d triangles, %d HTTP requests, %d bytes",
	Settings.Mesher, Settings.TileBatchSize, Settings.TileBatchSize, #Tiles, TriangleCount, Online.Http.Requests, Online.Http.Bytes))
