--!strict

local HttpJson = require(script.Parent.HttpJson)
local HttpRegionJob = require(script.Parent.HttpRegionJob)
local HttpTileBatch = require(script.Parent.HttpTileBatch)
local HttpPackPrefetch = require(script.Parent.HttpPackPrefetch)
local TileProvider = require(script.Parent.TileProvider)
local WaterData = require(game:GetService("ReplicatedStorage"):WaitForChild("EarthShared").WaterData)
local Resolution = require(game:GetService("ReplicatedStorage"):WaitForChild("EarthShared").Resolution)
local AppearanceData = require(game:GetService("ReplicatedStorage"):WaitForChild("EarthShared").AppearanceData)
local WaterColorLookup = require(game:GetService("ReplicatedStorage"):WaitForChild("EarthShared").WaterColorLookup)
local SurfaceAppearance = require(game:GetService("ReplicatedStorage"):WaitForChild("EarthShared").SurfaceAppearance)
local StreamData = require(game:GetService("ReplicatedStorage"):WaitForChild("EarthShared").StreamData)
local WaterNetworkColors = require(game:GetService("ReplicatedStorage"):WaitForChild("EarthShared").WaterNetworkColors)

local HttpTileProvider = {}
HttpTileProvider.__index = HttpTileProvider

local function Finite(Value)
	return type(Value) == "number" and Value == Value and math.abs(Value) < math.huge
end

function HttpTileProvider.New(Settings, Checkpoint, Progress)
	assert(table.find({2000, 5000, 10000, 20000}, Settings.RegionRadiusMeters), "Unsupported Rainier test radius")
	local Spacing = Resolution.ElevationSpacing(Settings.SampleSpacingMeters)
	assert(Settings.ChunkSizeMeters == 1920, "The elevation service provides 1920 m chunks")

	local Http = HttpJson.New(Settings)
	local Path = string.format("/v1/rainier/%d", Settings.RegionRadiusMeters)
	local Started = os.clock()
	local Manifest
	local PreparationMilliseconds = 0
	local OnDemand = Settings.TileServiceMode == "OnDemand"
	if OnDemand then
		Manifest, Path, PreparationMilliseconds = HttpRegionJob.Prepare(Http, Settings, Checkpoint, Progress)
	else
		Manifest = Http:Get(Path .. "/manifest.json", Checkpoint, true)
		Path ..= "/" .. Manifest.Id
	end

	local SourceRadius = if (Settings.SourceRegionRadiusMeters or 0) > 0 then Settings.SourceRegionRadiusMeters else Settings.RegionRadiusMeters
	assert(Manifest.Version == (if OnDemand then 2 else 1) and Manifest.RadiusMeters == SourceRadius,
		"Terrain manifest version or radius mismatch")
	assert(Manifest.ChunkSizeMeters == Settings.ChunkSizeMeters and Manifest.Spacing == Spacing,
		"Terrain manifest resolution mismatch")
	assert(type(Manifest.Id) == "string" and #Manifest.Id == 64 and string.match(Manifest.Id, "^%x+$"),
		"Invalid terrain dataset ID")
	local Latitude = if OnDemand then math.round(Settings.Latitude * 1000000) / 1000000 else 46.8523
	local Longitude = if OnDemand then math.round(Settings.Longitude * 1000000) / 1000000 else -121.7603
	assert(Manifest.Latitude == Latitude and Manifest.Longitude == Longitude, "Unexpected geographic origin")
	assert(type(Manifest.Name) == "string" and type(Manifest.Attribution) == "string", "Missing terrain provenance")
	assert(Finite(Manifest.MinElevation) and Finite(Manifest.MaxElevation)
		and Manifest.MinElevation > -500 and Manifest.MaxElevation < 9000
		and Manifest.MinElevation <= Manifest.MaxElevation, "Invalid terrain elevation range")
	local Extent = math.ceil(SourceRadius / Settings.ChunkSizeMeters) * Settings.ChunkSizeMeters
	assert(Manifest.MinX == -Extent and Manifest.MinZ == -Extent
		and Manifest.MaxX == Extent and Manifest.MaxZ == Extent, "Unexpected terrain extent")
	WaterData.Validate(Manifest, Settings.WaterMode)
	AppearanceData.Validate(Manifest, Settings.AppearanceMode)
	local Streams
	if Settings.StreamMode == "Prototype" then
		local Name = if Settings.RegionRadiusMeters == 20000 then "AlpsStreams20km"
			elseif Settings.RegionRadiusMeters == 10000 then "AlpsStreams10km"
			elseif Settings.RegionRadiusMeters == 5000 then "AlpsStreams5km" else "AlpsStreams"
		Streams = require(game:GetService("ServerStorage"):WaitForChild("EarthData"):WaitForChild(Name))
		StreamData.Validate(Streams, Settings)
	end

	return setmetatable({
		Grid                    = Manifest,
		Http                    = Http,
		Settings                = Settings,
		Path                    = Path,
		FetchMilliseconds       = (os.clock() - Started) * 1000,
		PreparationMilliseconds = PreparationMilliseconds,
		Batch                   = nil,
		Streams                 = Streams,
	}, HttpTileProvider)
end

function HttpTileProvider:Validate(Tiles, Settings)
	local Expected = #Tiles
	local SourceTiles
	if (Settings.SourceRegionRadiusMeters or 0) > Settings.RegionRadiusMeters then
		local Radius, Size = Settings.SourceRegionRadiusMeters, Settings.ChunkSizeMeters
		Expected = 0
		SourceTiles = {}
		for Row = math.floor(-Radius / Size), math.ceil(Radius / Size) - 1 do
			for Column = math.floor(-Radius / Size), math.ceil(Radius / Size) - 1 do
				local X = math.clamp(0, Column * Size, (Column + 1) * Size)
				local Z = math.clamp(0, Row * Size, (Row + 1) * Size)
				if X * X + Z * Z <= Radius * Radius then
					Expected += 1
					table.insert(SourceTiles, {Id = string.format("%d:%d@%g", Column, Row, Size), Column = Column, Row = Row,
						MinX = Column * Size, MinZ = Row * Size, Size = Size})
				end
			end
		end
	end
	assert(self.Grid.TileCount == Expected, "Manifest tile count disagrees with the source circular region plan")
	for _, Tile in Tiles do
		assert(Tile.Size == Settings.ChunkSizeMeters and Tile.MinX >= self.Grid.MinX and Tile.MinZ >= self.Grid.MinZ
			and Tile.MinX + Tile.Size <= self.Grid.MaxX and Tile.MinZ + Tile.Size <= self.Grid.MaxZ,
			"Tile extends outside the terrain manifest")
	end
	self.Tiles = Tiles
	if Settings.TileBatchSize == 2 then
		assert(not self.Batch, "Batch plan is already initialized")
		self.Batch = HttpTileBatch.New(Tiles, Settings.MaxChunks, SourceTiles)
	end
end

function HttpTileProvider:ValidateGrid(Tile, Grid)
	assert(type(Grid) == "table", "Tile is missing its elevation grid")
	local Spacing = self.Grid.Spacing
	local Width = Tile.Size / Spacing + 3
	assert(Grid.Id == self.Grid.Id and Grid.Latitude == self.Grid.Latitude and Grid.Longitude == self.Grid.Longitude,
		"Tile belongs to a different terrain dataset")
	assert(Grid.Spacing == Spacing and Grid.Width == Width and Grid.Height == Width,
		"Unexpected tile dimensions or missing normal-sampling halo")
	assert(Grid.MinX == Tile.MinX - Spacing and Grid.MinZ == Tile.MinZ - Spacing, "Misaligned elevation tile")
	assert(Finite(Grid.MinElevation) and Finite(Grid.MaxElevation)
		and Grid.MinElevation >= self.Grid.MinElevation and Grid.MaxElevation <= self.Grid.MaxElevation,
		"Tile elevation range disagrees with manifest")
	TileProvider.New(Grid):Validate({Tile}, self.Settings)
	AppearanceData.ValidateGrid(Grid, self.Settings.AppearanceMode)
end

function HttpTileProvider:FetchGrid(Tile, Checkpoint)
	local Grid
	if self.Settings.TileBatchSize == 2 then
		assert(self.Batch, "Validate the tile plan before fetching packs")
		local Started
		Grid = self.Batch:Get(Tile, self.Grid.Id, function(Suffix)
			Started = os.clock()
			return self.Http:Get(self.Path .. Suffix, Checkpoint)
		end, function(Planned, PackedGrid)
			self:ValidateGrid(Planned, PackedGrid)
		end, Checkpoint)
		if Started then
			self.FetchMilliseconds += (os.clock() - Started) * 1000
		end
	else
		local Started = os.clock()
		Grid = self.Http:Get(string.format("%s/%d/%d.json", self.Path, Tile.Column, Tile.Row), Checkpoint)
		self:ValidateGrid(Tile, Grid)
		self.FetchMilliseconds += (os.clock() - Started) * 1000
	end
	return Grid
end

function HttpTileProvider:PrepareWaterColors(Checkpoint)
	if self.WaterColorState == "Ready" then return end
	while self.WaterColorState == "Loading" do Checkpoint(true) end
	if self.WaterColorState == "Ready" then return end
	if self.WaterColorState == "Failed" then error(self.WaterColorError, 0) end
	self.WaterColorState = "Loading"
	local Started, PhaseStarted, LastProgress = os.clock(), os.clock(), -math.huge
	local Phase, Done = "Scan", 0
	local Timings = {Scan = 0, Fetch = 0, Samples = 0, Network = 0}
	local function Progress(Force)
		local Now = os.clock()
		if not Force and Now - LastProgress < 0.25 then return end
		LastProgress = Now
		local Live = table.clone(Timings)
		Live[Phase] += (Now - PhaseStarted) * 1000
		local Sample = {Phase = Phase, TilesDone = Done, TilesTotal = #self.Tiles,
			TotalMilliseconds = (Now - Started) * 1000, FetchMilliseconds = Live.Fetch,
			SampleMilliseconds = Live.Samples, NetworkMilliseconds = Live.Network, ScanMilliseconds = Live.Scan}
		self.WaterPreparation = Sample
		if self.StartupProgress then self.StartupProgress(Sample) end
	end
	local function SetPhase(Name)
		local Now = os.clock()
		Timings[Phase] += (Now - PhaseStarted) * 1000
		Phase, PhaseStarted = Name, Now
		Progress(false)
	end
	local function Step(ForceYield, OnYield, Limit)
		Checkpoint(ForceYield, OnYield, Limit)
		Progress(false)
	end
	self.PollWaterPreparationProgress = function() Progress(false) end
	Progress(true)
	local Prefetch
	local Success, Result = pcall(function()
		local Seeds = {}
		local StreamSeeds = {}
		local StreamConfidence = {}
		self.PreparedGrids = {}
		local Plan, Needed = {}, {}
		local StreamPresence
		if self.Streams then
			StreamPresence, self.StreamCandidates = StreamData.PresenceForTiles(self.Streams, self.Tiles, Step, true)
		end
		for _, Planned in self.Tiles do
			local Faces = WaterData.ForTile(self.Grid.Water, Planned, 0)
			local NeedsGrid = (Faces and #Faces > 0) or (StreamPresence and StreamPresence[Planned] == true)
			table.insert(Plan, {Tile = Planned, Faces = Faces, NeedsGrid = NeedsGrid})
			if NeedsGrid then table.insert(Needed, Planned) end
			Step()
		end
		if self.Settings.TileBatchSize == 2 then
			Prefetch = HttpPackPrefetch.New(Needed, 2, function(Tile, WorkerStep)
				return self:FetchGrid(Tile, WorkerStep)
			end, Checkpoint)
		end
		for Index, Entry in Plan do
			local Planned, Faces = Entry.Tile, Entry.Faces
			if Entry.NeedsGrid then
				SetPhase("Fetch")
				local Grid = if Prefetch then Prefetch:Wait(Planned, Step) else nil
				if not Grid then Grid = self:FetchGrid(Planned, Step) end
				self.PreparedGrids[Planned.Id] = Grid
				SetPhase("Samples")
				WaterColorLookup.AddGrid(Seeds, Planned, Grid, Faces, Step, SurfaceAppearance.Sample)
				if self.Streams then StreamData.Collect(self.Streams, StreamSeeds, Grid, Step, StreamConfidence) end
				SetPhase("Scan")
			end
			Done = Index
			Step()
		end
		SetPhase("Network")
		local Colors = WaterColorLookup.Build(Seeds, Step)
		if self.Streams then
			local Radius = self.Settings.RegionRadiusMeters
			-- ForTile returns coordinates relative to MinX/MinZ; keep these at zero
			-- so lake triangles share the stream layer's world coordinate system.
			local Origin = {MinX = 0, MinZ = 0, Size = Radius * 2}
			local LakeFaces = WaterData.ForTile(self.Grid.Water, Origin, Radius)
			self.StreamColors, Colors, self.NetworkColorDiagnostics = WaterNetworkColors.Build(
				self.Streams, StreamSeeds, StreamConfidence, LakeFaces, Colors, Step)
		end
		return Colors
	end)
	if not Success then
		if Prefetch then Prefetch:Cancel() end
		self.PreparedGrids = nil
		self.StreamCandidates = nil
		Progress(true)
		self.PollWaterPreparationProgress = nil
		self.WaterColorState, self.WaterColorError = "Failed", tostring(Result)
		error(self.WaterColorError, 0)
	end
	self.WaterColors, self.WaterColorState = Result, "Ready"
	Progress(true)
	self.WaterPreparation.Phase = "Ready"
	if self.StartupProgress then self.StartupProgress(self.WaterPreparation) end
	self.PollWaterPreparationProgress = nil
end

function HttpTileProvider:GetTile(Tile, Checkpoint)
	assert(self.Tiles and table.find(self.Tiles, Tile), "Tile is not in the validated plan")
	if self.Settings.AppearanceMode == "Dual" and self.Grid.Water then self:PrepareWaterColors(Checkpoint) end
	local Grid = self.PreparedGrids and self.PreparedGrids[Tile.Id]
	if Grid then self.PreparedGrids[Tile.Id] = nil else Grid = self:FetchGrid(Tile, Checkpoint) end
	local Faces = WaterData.ForTile(self.Grid.Water, Tile, self.Settings.ShorelineBlendMeters)
	local Colors = nil
	if self.WaterColors and Faces then
		Colors = {}
		-- Sparse numeric body maps are not dense arrays across Actor messages.
		-- Explicit string keys preserve every lake lookup during engine transport.
		for _, Face in Faces do Colors[tostring(Face.BodyIndex)] = self.WaterColors[Face.BodyIndex] end
	end
	return {Tile = Tile, Grid = Grid, Water = Faces, WaterColors = Colors,
		Streams = if self.Streams then StreamData.ForTile(self.Streams, Tile, self.StreamColors,
			if self.StreamCandidates then self.StreamCandidates[Tile] else nil) else nil}
end

return HttpTileProvider
