--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Stats = game:GetService("Stats")

local Shared = ReplicatedStorage:WaitForChild("EarthShared")
local Config = require(Shared.Config)
local FoliagePlacement = require(Shared.FoliagePlacement)
local FoliageTransport = require(Shared.FoliageTransport)
local BiomeRules = require(Shared.BiomeRules)
local TileMath = require(Shared.TileMath)

local TileProvider = require(script.Parent.TileProvider)
local HttpTileProvider = require(script.Parent.HttpTileProvider)
local Budget = require(script.Parent.Budget)
local BuildProfiler = require(script.Parent.BuildProfiler)
local ComputeProfiler = require(script.Parent.ComputeProfiler)
local RenderMetrics = require(script.Parent.RenderMetrics)
local WorldSummary = require(script.Parent.WorldSummary)
local MeshCache = require(script.Parent.MeshCache)
local Executor = require(script.Parent.Executor)
local ChunkBuilder = require(script.Parent.ChunkBuilder)
local ChunkScheduler = require(script.Parent.ChunkScheduler)
local SpawnService = require(script.Parent.SpawnService)

local WorldService = {}
WorldService.__index = WorldService

function WorldService.New(Bootstrap: Script, Grid, InitialSettings)
	assert(not workspace:FindFirstChild("EarthWorld"), "EarthWorld already exists; refusing to overwrite another system")
	assert(not ReplicatedStorage:FindFirstChild("EarthStatus"), "EarthStatus already exists")
	assert(not ServerScriptService:FindFirstChild("EarthRuntime"), "EarthRuntime already exists")

	local Root = Instance.new("Folder")
	Root.Name = "EarthWorld"
	Root:SetAttribute("EarthOwned", true)
	Root.Parent = workspace

	local Status = Instance.new("Folder")
	Status.Name = "EarthStatus"
	Status:SetAttribute("State", "Starting")
	Status:SetAttribute("Dataset", Grid.Name)
	Status:SetAttribute("Attribution", Grid.Attribution)
	Status:SetAttribute("Latitude", Grid.Latitude)
	Status:SetAttribute("Longitude", Grid.Longitude)
	Status.Parent = ReplicatedStorage

	local Runtime = Instance.new("Folder")
	Runtime.Name = "EarthRuntime"
	Runtime.Parent = ServerScriptService

	local Regenerate = Instance.new("BindableEvent")
	Regenerate.Name = "Regenerate"
	Regenerate.Parent = Runtime

	local self = setmetatable({
		Root       = Root,
		Status     = Status,
		Runtime    = Runtime,
		Bootstrap  = Bootstrap,
		Fixture    = Grid,
		Settings   = InitialSettings or Config.Resolve(),
		Cache      = MeshCache.New(16),
		Spawn      = SpawnService.New(Root),
		Generation = 0,
		Destroyed  = false,
		Token      = nil :: any,
		Active     = nil :: Model?,
		Connection = nil :: RBXScriptConnection?,
	}, WorldService)

	self.Connection = Regenerate.Event:Connect(function(Overrides)
		local Ok, Message = pcall(function()
			self:Generate(Overrides)
		end)

		if not Ok then
			Status:SetAttribute("LastError", tostring(Message))
			warn("[Earth] Settings rejected: " .. tostring(Message))
		end
	end)

	return self
end

function WorldService:Generate(Overrides)
	assert(not self.Destroyed, "World service has been destroyed")

	local Merged = table.clone(self.Settings)
	for Key, Value in Overrides or {} do
		Merged[Key] = Value
	end
	local Settings = Config.Resolve(Merged)
	local Tiles = TileMath.Plan(Settings)

	if self.Token then
		self.Token.Cancelled = true

		if self.Token.Executor then
			self.Token.Executor:Destroy()
		end

		if self.Token.Staging then
			if self.Token.Staging.Parent == self.Root and not self.Active then
				self.Active = self.Token.Staging
				self.Active:SetAttribute("Incomplete", true)
			else
				self.Token.Staging:Destroy()
			end
			self.Token.Staging = nil
		end

		if self.Token.Work then
			self.Token.Work:Destroy()
		end
	end

	self.Generation += 1

	local Token: any = {
		Cancelled = false,
		Id        = self.Generation,
	}

	self.Token = Token

	local function IsCurrent()
		return not self.Destroyed and not Token.Cancelled and self.Token == Token
	end

	local Status = self.Status
	local BuildTotals = BuildProfiler.NewTotals()
	local ComputeTotals = ComputeProfiler.NewTotals()
	local RenderTotals = RenderMetrics.New()
	Status:SetAttribute("ProfileBuild", Settings.ProfileBuild)
	Status:SetAttribute("ProfileCompute", Settings.ProfileCompute)
	BuildProfiler.Publish(Status, BuildTotals)
	ComputeProfiler.Publish(Status, ComputeTotals)
	RenderMetrics.Publish(Status, RenderTotals)
	Status:SetAttribute("RenderMode", Settings.RenderMode)
	Status:SetAttribute("AppearanceMode", Settings.AppearanceMode)
	Status:SetAttribute("StreamComputeMilliseconds", 0)
	Status:SetAttribute("StreamSegments", 0)
	if not self.Active then Status:SetAttribute("StreamAttribution", ""); Status:SetAttribute("StreamLayerId", "") end
	for _, Name in {"ImageryFaces", "PaletteFaces", "ClassFallbackFaces", "MaskedWaterFaces", "WaterImageryFaces", "WaterInterpolatedFaces", "WaterPaletteFaces"} do
		Status:SetAttribute("Appearance" .. Name, 0)
	end
	Status:SetAttribute("Generation", Token.Id)
	Status:SetAttribute("State", "Loading")
	Status:SetAttribute("LastError", "")
	Status:SetAttribute("ReadyChunks", 0)
	Status:SetAttribute("TotalChunks", #Tiles)
	Status:SetAttribute("SurfaceTriangles", 0)
	Status:SetAttribute("WaterMode", Settings.WaterMode)
	Status:SetAttribute("ShorelineBlendMeters", Settings.ShorelineBlendMeters)
	Status:SetAttribute("WaterTriangles", 0)
	Status:SetAttribute("WaterBodies", 0)
	Status:SetAttribute("WaterSkipped", 0)
	Status:SetAttribute("TotalTriangles", 0)
	Status:SetAttribute("ComputeMilliseconds", 0)
	Status:SetAttribute("BuildMilliseconds", 0)
	Status:SetAttribute("ElapsedSeconds", 0)
	Status:SetAttribute("WaterPreparationPhase", "Idle")
	for _, Name in {"TotalMilliseconds", "FetchMilliseconds", "SampleMilliseconds", "NetworkMilliseconds", "ScanMilliseconds", "TilesDone", "TilesTotal"} do
		Status:SetAttribute("WaterPreparation" .. Name, 0)
	end
	Status:SetAttribute("FetchMilliseconds", 0)
	Status:SetAttribute("PreparationMilliseconds", 0)
	Status:SetAttribute("PreparationJobId", "")
	Status:SetAttribute("ElevationProvider", "")
	Status:SetAttribute("VerticalDatum", "")
	Status:SetAttribute("FallbackReason", "")
	Status:SetAttribute("HttpRequests", 0)
	Status:SetAttribute("DownloadBytes", 0)
	Status:SetAttribute("HttpRetries", 0)
	Status:SetAttribute("PeakServerMemoryMb", Stats:GetTotalMemoryUsageMb())
	Status:SetAttribute("Executor", Settings.Executor)
	Status:SetAttribute("BudgetMilliseconds", Settings.BudgetMilliseconds)
	Status:SetAttribute("ComputeBudgetMilliseconds", Settings.ComputeBudgetMilliseconds)
	Status:SetAttribute("TileBatchSize", Settings.TileBatchSize)
	Status:SetAttribute("CollisionFidelity", Settings.CollisionFidelity)
	Status:SetAttribute("StudsPerMeter", Settings.StudsPerMeter)
	Status:SetAttribute("SampleSpacingMeters", Settings.SampleSpacingMeters)
	Status:SetAttribute("ElevationSpacingMeters", 0)
	Status:SetAttribute("Mesher", Settings.Mesher)
	Status:SetAttribute("TerrainSeed", Settings.TerrainSeed)
	Status:SetAttribute("ElevationExaggeration", Settings.ElevationExaggeration)
	Status:SetAttribute("ShowDebug", Settings.ShowDebug)
	Status:SetAttribute("RegionRadiusMeters", Settings.RegionRadiusMeters)
	Status:SetAttribute("SourceRegionRadiusMeters", if (Settings.SourceRegionRadiusMeters or 0) > 0 then Settings.SourceRegionRadiusMeters else Settings.RegionRadiusMeters)

	if not self.Active then
		self.Spawn:Prepare(self.Fixture, Settings)
	end

	task.spawn(function()
		local Started = os.clock()

		local Staging = Instance.new("Model")
		Staging.Name = "Generation_" .. Token.Id
		Staging:SetAttribute("Generation", Token.Id)
		Token.Staging = Staging

		local Work = Instance.new("Folder")
		Work.Name = "Generation_" .. Token.Id
		Work.Parent = self.Runtime
		Token.Work = Work
		local Provider
		local Reporting = true
		-- Keep progress live even while an HTTP/engine call is yielding.
		task.spawn(function()
			while Reporting and IsCurrent() do
				task.wait(0.5)
				if not Reporting or not IsCurrent() then break end
				Status:SetAttribute("ElapsedSeconds", os.clock() - Started)
				if Provider and Provider.PollWaterPreparationProgress then Provider.PollWaterPreparationProgress() end
				if Provider and Provider.Http then
					Status:SetAttribute("HttpRequests", Provider.Http.Requests)
					Status:SetAttribute("HttpRetries", Provider.Http.Retries)
					Status:SetAttribute("DownloadBytes", Provider.Http.Bytes)
					Status:SetAttribute("FetchMilliseconds", Provider.FetchMilliseconds)
				end
			end
		end)

		local Success, Failure = pcall(function()
			local Checkpoint = Budget.New(Settings.BudgetMilliseconds, IsCurrent)
			Status:SetAttribute("State", "FetchingManifest")
			local function PreparationProgress(State, JobId, Milliseconds, Http)
				Checkpoint()
				Status:SetAttribute("State", "Preparation" .. State)
				Status:SetAttribute("PreparationJobId", JobId)
				Status:SetAttribute("PreparationMilliseconds", Milliseconds)
				Status:SetAttribute("ElapsedSeconds", os.clock() - Started)
				Status:SetAttribute("HttpRequests", Http.Requests)
				Status:SetAttribute("HttpRetries", Http.Retries)
				Status:SetAttribute("DownloadBytes", Http.Bytes)
			end
			Provider = if Settings.Provider == "Http" then HttpTileProvider.New(Settings, Checkpoint, PreparationProgress)
				else TileProvider.New(self.Fixture)
			Provider.StartupProgress = function(Sample)
				if not IsCurrent() then return end
				Status:SetAttribute("WaterPreparationPhase", Sample.Phase)
				for _, Name in {"TotalMilliseconds", "FetchMilliseconds", "SampleMilliseconds", "NetworkMilliseconds", "ScanMilliseconds", "TilesDone", "TilesTotal"} do
					Status:SetAttribute("WaterPreparation" .. Name, Sample[Name])
				end
			end
			Provider:Validate(Tiles, Settings)
			Checkpoint()

			local Grid = Provider.Grid
			local Biome = Grid.Biome or (if Settings.FoliageEnabled then BiomeRules.Resolve(Grid.Latitude, Grid.Longitude) else nil)
			local Foliage
			if Settings.FoliageEnabled then
				Foliage = Instance.new("Folder")
				Foliage.Name = "FoliageData"
				Foliage:SetAttribute("Rules", FoliagePlacement.Version)
				Foliage:SetAttribute("Biome", Biome.Id)
				Foliage:SetAttribute("GroundSchema", 2)
				Foliage:SetAttribute("DensityVersion", FoliagePlacement.DensityVersion)
				Foliage:SetAttribute("MaxDensity", 8)
				Foliage:SetAttribute("FootprintStuds", Settings.FoliageFootprintStuds)
				local Grounding = Instance.new("Folder")
				Grounding.Name = "Grounding"
				Grounding.Parent = Foliage
				if Settings.FoliageForestRegion then
					local Canopy=Instance.new("Folder")
					Canopy.Name="CanopyGrounding";Canopy.Parent=Foliage
				end
				for _, Name in {"StudsPerMeter", "ElevationOriginMeters", "ElevationExaggeration", "WorldOffsetX", "WorldOffsetY", "WorldOffsetZ"} do
					Foliage:SetAttribute(Name, Settings[Name])
				end
				Foliage.Parent = Staging
			end
			Staging:SetAttribute("WorldRevision", Grid.WorldRevision or Grid.Id)
			local FoliageMilliseconds, FoliageCount = 0, 0
			Status:SetAttribute("FoliageDataBytes", 0)
			local DensityCounts = {[1] = 0, [2] = 0, [4] = 0, [8] = 0}
			for Density in DensityCounts do Status:SetAttribute("FoliageCandidates" .. Density .. "x", 0) end
			local Appearance = Grid.Appearance
			if Provider.Streams then
				Staging:SetAttribute("StreamLayerId", Provider.Streams.Id)
				Staging:SetAttribute("StreamAttribution", Provider.Streams.Attribution)
				Status:SetAttribute("StreamSegments", #Provider.Streams.Edges)
				if not self.Active then
					Status:SetAttribute("StreamLayerId", Provider.Streams.Id)
					Status:SetAttribute("StreamAttribution", Provider.Streams.Attribution)
				end
			end
			if Appearance and not self.Active then
				Status:SetAttribute("AppearanceAttribution", Appearance.Attribution)
			end
			Status:SetAttribute("ElevationSpacingMeters", Grid.Spacing)
			local Water = Grid.Water
			Status:SetAttribute("WaterBodies", if Water then #Water.Bodies else 0)
			Status:SetAttribute("WaterSkipped", if Water then #Water.Skipped else 0)
			if Water then
				Status:SetAttribute("WaterAttribution", Water.Attribution)
			end
			local LowestY = Settings.WorldOffsetY + (Grid.MinElevation - Settings.CollisionDepthMeters
				- Settings.ElevationOriginMeters) * Settings.StudsPerMeter * Settings.ElevationExaggeration
			assert(LowestY > workspace.FallenPartsDestroyHeight + 32,
				"Terrain extends below the world safety floor; lower ElevationOriginMeters or raise WorldOffsetY")
			Status:SetAttribute("Dataset", Grid.Name)
			Status:SetAttribute("DatasetId", Grid.Id)
			Status:SetAttribute("Attribution", Grid.Attribution)
			Status:SetAttribute("Latitude", Grid.Latitude)
			Status:SetAttribute("Longitude", Grid.Longitude)
			Status:SetAttribute("ElevationProvider", Grid.Provider or "USGS")
			Status:SetAttribute("VerticalDatum", Grid.VerticalDatum or "Source-native")
			Status:SetAttribute("FallbackReason", Grid.FallbackReason or "")
			Status:SetAttribute("PreparationMilliseconds", Provider.PreparationMilliseconds or 0)

			-- Stress clients may consume complete per-tile payloads during the first
			-- progressive build; normal clients still wait for FoliageReady.
			Staging:SetAttribute("FoliageIncrementalReady", Settings.FoliageEnabled)
			local Progressive = self.Active == nil
			if Progressive then
				self.Spawn:Prepare(Grid, Settings)
				Staging.Parent = self.Root
			end
			local CenterChunks = 0

			local Executor = Executor.New(Settings, self.Bootstrap, Work, IsCurrent, self.Cache, Biome)
			Token.Executor = Executor

			local function Report(Phase, TileId, Mesh, ComputeMilliseconds, BuildMilliseconds, BuildSample, ComputeSample, RenderSample, FoliageResult)
				if not IsCurrent() then
					return
				end

				Status:SetAttribute("State", Phase)
				Status:SetAttribute("CurrentTile", TileId)
				Status:SetAttribute("ElapsedSeconds", os.clock() - Started)
				local Memory = Stats:GetTotalMemoryUsageMb()
				Status:SetAttribute("ServerMemoryMb", Memory)
				Status:SetAttribute("PeakServerMemoryMb", math.max(Memory, Status:GetAttribute("PeakServerMemoryMb")))
				if Provider.Http then
					Status:SetAttribute("HttpRequests", Provider.Http.Requests)
					Status:SetAttribute("DownloadBytes", Provider.Http.Bytes)
					Status:SetAttribute("HttpRetries", Provider.Http.Retries)
					Status:SetAttribute("FetchMilliseconds", Provider.FetchMilliseconds)
				end

				if Phase == "ChunkReady" then
					Status:SetAttribute("StreamComputeMilliseconds", Status:GetAttribute("StreamComputeMilliseconds")
						+ (if ComputeMilliseconds == 0 then 0 else Mesh.StreamComputeMilliseconds or 0))
					if Foliage then
						local FoliageStarted = os.clock()
						local CandidatePayload, GroundPayload
						if FoliageResult and FoliageResult.CandidatePayload then
							CandidatePayload, GroundPayload = FoliageResult.CandidatePayload, FoliageResult.GroundPayload
							FoliageCount += FoliageResult.Count
							for Density in DensityCounts do DensityCounts[Density] += FoliageResult.DensityCounts[tostring(Density)] end
						else
							local Candidates, Ground
							if FoliageResult then Candidates, Ground = FoliageResult.Candidates, FoliageResult.Ground
							else
								Candidates, Ground = FoliagePlacement.Plan(Mesh, Settings, Biome, Checkpoint)
								Ground = FoliageTransport.PackGround(Ground, Checkpoint)
							end
							FoliageCount += #Candidates
							for _, Candidate in Candidates do
								for Density in DensityCounts do if FoliagePlacement.Tier(Candidate) <= Density then DensityCounts[Density] += 1 end end
							end
							local Http = game:GetService("HttpService")
							CandidatePayload, GroundPayload = Http:JSONEncode(Candidates), Http:JSONEncode(Ground)
						end
						for Density, Count in DensityCounts do Status:SetAttribute("FoliageCandidates" .. Density .. "x", Count) end
						local Data = FoliageTransport.Write("Tile_" .. Mesh.Tile.Column .. "_" .. Mesh.Tile.Row, CandidatePayload)
						Data.Parent = Foliage
						local GroundData = FoliageTransport.Write(Data.Name, GroundPayload)
						GroundData.Parent = Foliage.Grounding
						if FoliageResult and FoliageResult.CanopyPayload then
							local CanopyData=FoliageTransport.Write(Data.Name,FoliageResult.CanopyPayload)
							CanopyData.Parent=Foliage.CanopyGrounding
							Status:SetAttribute("FoliageDataBytes",Status:GetAttribute("FoliageDataBytes")+#FoliageResult.CanopyPayload)
						end
						Status:SetAttribute("FoliageDataBytes", Status:GetAttribute("FoliageDataBytes") + #CandidatePayload + #GroundPayload)
						FoliageMilliseconds += (os.clock() - FoliageStarted) * 1000 + (if FoliageResult then FoliageResult.Milliseconds else 0)
					end
					for Name, Count in Mesh.AppearanceCounts or {} do
						Status:SetAttribute("Appearance" .. Name, Status:GetAttribute("Appearance" .. Name) + Count)
					end
					if RenderSample then
						RenderMetrics.Add(RenderTotals, RenderSample)
						RenderMetrics.Publish(Status, RenderTotals)
					end
					if BuildSample then
						BuildProfiler.Add(BuildTotals, BuildSample, TileId)
					end
					if ComputeSample then
						ComputeProfiler.Add(ComputeTotals, ComputeSample, TileId)
					end
					Status:SetAttribute("ReadyChunks", Status:GetAttribute("ReadyChunks") + 1)
					Status:SetAttribute("WaterTriangles", Status:GetAttribute("WaterTriangles") + (Mesh.WaterTriangleCount or 0))

					Status:SetAttribute(
						"SurfaceTriangles",
						Status:GetAttribute("SurfaceTriangles") + Mesh.SurfaceTriangleCount
					)

					Status:SetAttribute(
						"TotalTriangles",
						Status:GetAttribute("TotalTriangles") + #Mesh.Indices / 3
					)

					Status:SetAttribute(
						"ComputeMilliseconds",
						Status:GetAttribute("ComputeMilliseconds") + ComputeMilliseconds
					)

					Status:SetAttribute(
						"BuildMilliseconds",
						Status:GetAttribute("BuildMilliseconds") + BuildMilliseconds
					)

					if Progressive and (Mesh.Tile.Column == -1 or Mesh.Tile.Column == 0)
						and (Mesh.Tile.Row == -1 or Mesh.Tile.Row == 0) then
						CenterChunks += 1
						if CenterChunks == 4 then
							self.Spawn:Commit(Staging, Grid, Settings)
						end
					end
				end
			end

			ChunkScheduler.Run(
				Tiles,
				Provider,
				Executor,
				ChunkBuilder,
				Settings,
				Staging,
				IsCurrent,
				Report
			)

			assert(IsCurrent(), "Earth generation cancelled")

			Staging.Parent = self.Root
			self.Spawn:Prepare(Grid, Settings)
			self.Spawn:Commit(Staging, Grid, Settings)

			local Previous = self.Active
			self.Active = Staging
			Staging:SetAttribute("FoliageReady", true)
			if Foliage and not Settings.CompactLogs then
				print(string.format("[Earth] Foliage | %s | Biome: %s | Candidates: %d | Plan: %.1fms (including budget waits)", FoliagePlacement.Version, Biome.Id, FoliageCount, FoliageMilliseconds))
			end
			Token.Staging = nil

			if Previous then
				Previous:Destroy()
			end
			Status:SetAttribute("WaterAttribution", if Water then Water.Attribution else "")
			Status:SetAttribute("AppearanceAttribution", if Appearance then Appearance.Attribution else "")
			Status:SetAttribute("StreamAttribution", if Provider.Streams then Provider.Streams.Attribution else "")
			Status:SetAttribute("StreamLayerId", if Provider.Streams then Provider.Streams.Id else "")

			BuildProfiler.Publish(Status, BuildTotals)
			ComputeProfiler.Publish(Status, ComputeTotals)
			Status:SetAttribute("State", "Ready")
			Status:SetAttribute("ElapsedSeconds", os.clock() - Started)

			if Settings.CompactLogs then
				print(WorldSummary.Format(Status, Settings, Grid, Provider, RenderTotals, BuildTotals, ComputeTotals,
					if Foliage then {Biome = Biome.Id, Count = FoliageCount, Milliseconds = FoliageMilliseconds} else nil))
			else
			print(string.format(
				"[Earth] Ready | Generation %d | Radius %.1f km | Steepness %.2fx | %s / %s | Tile batch %dx%d | Collision %s\010Chunks: %d | Requests: %d | Surface triangles: %d\010Compute: %.1fms | Build: %.1fms | Fetch: %.2fs\010Elapsed: %.2fs | Memory: %.1fMB",
				Token.Id,
				Settings.RegionRadiusMeters / 1000,
				Settings.ElevationExaggeration,
				Settings.Mesher,
				Settings.Executor,
				Settings.TileBatchSize,
				Settings.TileBatchSize,
				Settings.CollisionFidelity,
				Status:GetAttribute("ReadyChunks"),
				Status:GetAttribute("HttpRequests"),
				Status:GetAttribute("SurfaceTriangles"),
				Status:GetAttribute("ComputeMilliseconds"),
				Status:GetAttribute("BuildMilliseconds"),
				Status:GetAttribute("FetchMilliseconds") / 1000,
				Status:GetAttribute("ElapsedSeconds"),
				Status:GetAttribute("ServerMemoryMb")
			) .. (if Settings.Provider == "Http" and Settings.TileServiceMode == "OnDemand" then string.format(
				"\010[Earth] Source: %s | Origin: %.6f, %.6f | Preparation: %.2fs | Datum: %s | Fallback: %s",
				Grid.Provider, Grid.Latitude, Grid.Longitude, (Provider.PreparationMilliseconds or 0) / 1000,
				Grid.VerticalDatum, if Grid.FallbackReason == "" then "None" else Grid.FallbackReason
			) else "") .. string.format(
				"\010[Earth] Resolution | Mesh: %g m | DEM: %g m",
				Settings.SampleSpacingMeters, Grid.Spacing
			) .. string.format(
				"\010[Earth] Budget targets | Compute: %.1fms | Build/fetch: %.1fms",
				Settings.ComputeBudgetMilliseconds, Settings.BudgetMilliseconds
			) .. (if Water then string.format(
				"\010[Earth] Water: Lakes | Bodies: %d | Omitted: %d\010Water surface triangles: %d | Solid / walkable\010Shoreline transition: %.0f m\010Levels: same DEM snapshot; not measured water levels",
				#Water.Bodies, #Water.Skipped, Status:GetAttribute("WaterTriangles"), Settings.ShorelineBlendMeters
			) else "") .. (if Appearance then string.format(
				"\010[Earth] Appearance: Dual | Flat per-triangle RGB"
					.. "\010Materials: %s\010Colors: %s"
					.. "\010Source preparation: %.2fs | Download: %.1f KiB"
					.. "\010Grid coverage: land cover %.1f%% | RGB %.1f%%"
					.. "\010Imagery faces: %d | Palette fallback: %d"
					.. "\010Class fallback: %d | Water RGB/fill/blue: %d/%d/%d",
				Appearance.LandCover, Appearance.Imagery, Appearance.PreparationMilliseconds / 1000,
				Status:GetAttribute("DownloadBytes") / 1024,
				Appearance.LandCoverValidSamples / Appearance.SampleCount * 100,
				Appearance.ImageryValidSamples / Appearance.SampleCount * 100,
				Status:GetAttribute("AppearanceImageryFaces"), Status:GetAttribute("AppearancePaletteFaces"),
				Status:GetAttribute("AppearanceClassFallbackFaces"), Status:GetAttribute("AppearanceWaterImageryFaces"),
				Status:GetAttribute("AppearanceWaterInterpolatedFaces"),
				Status:GetAttribute("AppearanceWaterPaletteFaces")
			) else "") .. "\010" .. RenderMetrics.Format(RenderTotals, Settings.RenderMode, Settings.AppearanceMode)
				.. (if Settings.ProfileBuild then "\010" .. BuildProfiler.Format(BuildTotals) else "")
				.. (if Settings.ProfileCompute then "\010" .. ComputeProfiler.Format(ComputeTotals) else ""))
			end
		end)

		Reporting = false
		if Token.Executor then
			Token.Executor:Destroy()
			Token.Executor = nil
		end

		Work:Destroy()
		Token.Work = nil

		if not Success then
			if Token.Staging then
				if IsCurrent() and Staging.Parent == self.Root and not self.Active then
					self.Active = Staging
					Staging:SetAttribute("Incomplete", true)
				else
					Staging:Destroy()
				end
				Token.Staging = nil
			end

			if IsCurrent() then
				BuildProfiler.Publish(Status, BuildTotals)
				ComputeProfiler.Publish(Status, ComputeTotals)
				Status:SetAttribute("State", "Failed")
				Status:SetAttribute("LastError", tostring(Failure))
				warn("[Earth] " .. tostring(Failure))
			end
		end
	end)
end

function WorldService:Destroy()
	if self.Destroyed then
		return
	end

	self.Destroyed = true

	if self.Token then
		self.Token.Cancelled = true

		if self.Token.Executor then
			self.Token.Executor:Destroy()
		end

		if self.Token.Staging then
			self.Token.Staging:Destroy()
		end
	end

	if self.Connection then
		self.Connection:Disconnect()
	end

	self.Spawn:Destroy()
	self.Cache:Destroy()
	self.Root:Destroy()
	self.Runtime:Destroy()
	self.Status:Destroy()
end

return WorldService
