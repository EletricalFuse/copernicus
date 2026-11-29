--!strict

local FileSystem = require("@lune/fs")
local Luau = require("@lune/luau")
local Task = require("@lune/task")

local function Load(Path, Environment)
	return Luau.load(FileSystem.readFile(Path), {debugName = Path, environment = Environment})()
end

local Written = {}
local Shared = {Types = {}, FoliagePlacement={Version="test",DensityVersion="test",Plan=function() error("Must use worker payload") end},
 FoliageTransport={Write=function(Name,Payload) table.insert(Written,{Name=Name,Payload=Payload}); return {Name=Name} end}}
local function Identity(Value) return Value end
Shared.Resolution = Load("ReplicatedStorage/EarthShared/Resolution.luau", {})
Shared.Config = Load("ReplicatedStorage/EarthShared/Config.luau", {script = {Parent = Shared}, require = Identity})
Shared.TileMath = Load("ReplicatedStorage/EarthShared/TileMath.luau", {script = {Parent = Shared}, require = Identity})
local Budget = Load("ServerScriptService/EarthServer/Budget.luau", {task = Task})
local MeshCache = Load("ServerScriptService/EarthServer/MeshCache.luau", {})
local BuildProfiler = Load("ServerScriptService/EarthServer/BuildProfiler.luau", {})
local ComputeProfiler = Load("ServerScriptService/EarthServer/ComputeProfiler.luau", {})
local RenderMetrics = Load("ServerScriptService/EarthServer/RenderMetrics.luau", {})
local WorldSummary = Load("ServerScriptService/EarthServer/WorldSummary.luau", {script = {Parent = {BuildProfiler = BuildProfiler, ComputeProfiler = ComputeProfiler}}, require = Identity})

local MockObjects={}
local function NewInstance(ClassName)
	local Object = {ClassName = ClassName, Attributes = {}, Destroyed = false}
	table.insert(MockObjects,Object)
	setmetatable(Object,{__index=function(Self,Name)
	 for _,Child in MockObjects do if rawget(Child,"Parent")==Self and rawget(Child,"Name")==Name and not Child.Destroyed then return Child end end
	 return nil
	end})
	function Object:SetAttribute(Name, Value) self.Attributes[Name] = Value end
	function Object:GetAttribute(Name) return self.Attributes[Name] end
	function Object:FindFirstChild() return nil end
	function Object:Destroy() self.Destroyed = true; self.Parent = nil end
	Object.Event = {Connect = function() return {Disconnect = function() end} end}
	return Object
end

local function Harness()
	local Workspace = NewInstance("Workspace")
	Workspace.FallenPartsDestroyHeight = -500
	local ReplicatedStorage = NewInstance("ReplicatedStorage")
	function ReplicatedStorage:WaitForChild() return Shared end
	local ServerScriptService = NewInstance("ServerScriptService")
	local Grid = {Biome={Id="test-biome"}, Name = "Test", Attribution = "Test", Id = "Test", Latitude = 46, Longitude = -121, Spacing = 30, MinElevation = 3600, MaxElevation = 4400}
	local Control = {
		Release = true,
		Fail    = false,
		Started = false,
		Commits = 0,
		Output  = {},
	}
	local Provider = {New = function() return {Grid = Grid, Validate = function() end} end}
	local HttpProvider = {
		New = function(Settings)
			local Result = Provider.New()
			Result.Grid = table.clone(Grid)
			Result.Grid.Spacing = math.min(Settings.SampleSpacingMeters, 120)
			Result.Grid.Water = Control.Water
			Result.Grid.Appearance = Control.Appearance
			Result.Grid.Provider = "Copernicus"
			Result.Grid.VerticalDatum = "Test"
			Result.Grid.FallbackReason = ""
			Result.Http = {Requests = 13, Bytes = 1200, Retries = 0}
			Result.FetchMilliseconds = 1250
			return Result
		end,
	}
	local Spawn = {
		New = function()
			return {
				Prepare = function() end,
				Commit  = function(_, Model)
					assert(Model.Parent ~= nil and not Model.Destroyed)
					Control.Commits += 1
				end,
				Destroy = function() end,
			}
		end,
	}
	local Executor = {New = function() return {Destroy = function() end} end}
	local Scheduler = {
		Run = function(Tiles, _, _, _, Settings, Staging, IsCurrent, Report)
			Control.Started = true
			Control.Staging = Staging
			while not Control.Release and IsCurrent() do Task.wait() end
			assert(IsCurrent(), "cancelled")
			for _, Tile in Tiles do
				local Sample = if Settings.ProfileBuild then BuildProfiler.New(0):Finish(0.001) else nil
				local ComputeSample = if Settings.ProfileCompute then ComputeProfiler.New(0):Finish(0.001) else nil
				local RenderSample = RenderMetrics.New()
				RenderSample.MeshParts = if Settings.RenderMode == "Grouped" then 3 else 1
				RenderSample.VisualParts = if Settings.RenderMode == "Grouped" then 2 else 1
				RenderSample.CollisionParts = 1
				RenderSample.VisualTriangles = 1
				RenderSample.CollisionTriangles = 1
				Report("ChunkReady", Tile.Id, {Tile = Tile, SurfaceTriangleCount = 2, Indices = {1, 2, 3},
					WaterTriangleCount = if Control.Water then 1 else 0,
					AppearanceCounts = Control.AppearanceCounts}, 1, 1, Sample, ComputeSample, RenderSample, Control.WorkerPayload)
				if Control.Fail then error("test build failure") end
			end
		end,
	}
	local Modules = {
		TileProvider     = Provider,
		HttpTileProvider = HttpProvider,
		Budget           = Budget,
		BuildProfiler    = BuildProfiler,
		ComputeProfiler  = ComputeProfiler,
		RenderMetrics    = RenderMetrics,
		WorldSummary     = WorldSummary,
		MeshCache        = MeshCache,
		Executor         = Executor,
		ChunkBuilder     = {},
		ChunkScheduler   = Scheduler,
		SpawnService     = Spawn,
	}
	local WorldService = Load("ServerScriptService/EarthServer/WorldService.luau", {
		script    = {Parent = Modules},
		require   = Identity,
		task      = Task,
		Instance  = {new = NewInstance},
		workspace = Workspace,
		print     = function(Message) table.insert(Control.Output, Message) end,
		game      = {
			GetService = function(_, Name)
				if Name == "ReplicatedStorage" then return ReplicatedStorage end
				if Name == "ServerScriptService" then return ServerScriptService end
				if Name == "Stats" then return {GetTotalMemoryUsageMb = function() return 100 end} end
				error(Name)
			end,
		},
	})
	return WorldService.New({}, Grid, {CompactLogs = false}), Control
end

local function Until(Condition)
	local Deadline = os.clock() + 3
	while not Condition() do
		assert(os.clock() < Deadline, "Lifecycle test timed out")
		Task.wait()
	end
end

local World, Control = Harness()
Control.Release = false
World:Generate()
Until(function() return Control.Started end)
assert(Control.Staging.Parent == World.Root and World.Active == nil)
Control.Release = true
Until(function() return World.Status:GetAttribute("State") == "Ready" end)
assert(Control.Commits == 2 and World.Active == Control.Staging)
assert(#Control.Output == 1)
assert(not string.find(Control.Output[1], "[Earth] Build profile", 1, true))
assert(not string.find(Control.Output[1], "[Earth] Compute profile", 1, true))
assert(World.Status:GetAttribute("ProfileCompute") == false and World.Status:GetAttribute("ComputeProfileChunks") == 0)
assert(World.Status:GetAttribute("ComputeBudgetMilliseconds") == 1.5 and World.Status:GetAttribute("BudgetMilliseconds") == 1.5)
assert(string.find(Control.Output[1], "[Earth] Budget targets | Compute: 1.5ms | Build/fetch: 1.5ms", 1, true))
assert(string.find(Control.Output[1], "[Earth] Resolution | Mesh: 30 m | DEM: 30 m", 1, true))
assert(World.Status:GetAttribute("ElevationSpacingMeters") == 30)
assert(World.Status:GetAttribute("ProfileBuild") == false and World.Status:GetAttribute("BuildProfileChunks") == 0)
assert(string.find(Control.Output[1], "[Earth] Ready | Generation 1", 1, true))
assert(string.find(Control.Output[1], "Tile batch 1x1", 1, true))
assert(string.find(Control.Output[1], "Collision PreciseConvexDecomposition", 1, true))
assert(World.Status:GetAttribute("CollisionFidelity") == "PreciseConvexDecomposition")
assert(World.Status:GetAttribute("RenderMode") == "Grouped" and World.Status:GetAttribute("RenderMeshParts") == 12)
assert(World.Status:GetAttribute("RenderChunks") == 4 and World.Status:GetAttribute("RenderCollisionParts") == 4)
assert(string.find(Control.Output[1], "[Earth] Renderer: Grouped", 1, true))
assert(string.find(Control.Output[1], "Chunks: 4 | Requests: 0 | Surface triangles: 8", 1, true))
assert(string.find(Control.Output[1], "Compute: 4.0ms | Build: 4.0ms | Fetch: 0.00s", 1, true))
assert(string.find(Control.Output[1], string.format("Elapsed: %.2fs | Memory: %.1fMB",
	World.Status:GetAttribute("ElapsedSeconds"), World.Status:GetAttribute("ServerMemoryMb")), 1, true))
print("PASS first generation publishes progressively and commits center collision before completion")

local Previous = World.Active
local PreviousToken = World.Token
assert(not pcall(World.Generate, World, {CollisionFidelity = "Hull"}))
assert(not pcall(World.Generate, World, {RenderMode = "Invalid"}))
assert(not pcall(World.Generate, World, {ComputeBudgetMilliseconds = 9}))
assert(World.Active == Previous and not Previous.Destroyed and World.Token == PreviousToken)
assert(World.Status:GetAttribute("State") == "Ready" and World.Status:GetAttribute("Generation") == 1)
assert(World.Status:GetAttribute("CollisionFidelity") == "PreciseConvexDecomposition" and #Control.Output == 1)
print("PASS invalid collision settings leave the active world and its diagnostics unchanged")

Control.Started, Control.Release = false, false
World:Generate({Provider = "Http", TileBatchSize = 2, ProfileBuild = true, ProfileCompute = true,
	CollisionFidelity = "Default", ComputeBudgetMilliseconds = 3, RenderMode = "Single",
	SampleSpacingMeters = 120, ChunkSizeMeters = 1920})
Until(function() return Control.Started end)
assert(Control.Staging.Parent == nil and not Previous.Destroyed)
Control.Release = true
Until(function() return World.Status:GetAttribute("State") == "Ready" end)
assert(Previous.Destroyed and World.Active == Control.Staging)
assert(#Control.Output == 2)
assert(string.find(Control.Output[2], "[Earth] Ready | Generation 2", 1, true))
assert(string.find(Control.Output[2], "Tile batch 2x2", 1, true))
assert(string.find(Control.Output[2], "Collision Default", 1, true))
assert(not string.find(Control.Output[2], "Collision PreciseConvexDecomposition", 1, true))
assert(World.Status:GetAttribute("CollisionFidelity") == "Default")
assert(World.Status:GetAttribute("TileBatchSize") == 2)
assert(World.Status:GetAttribute("RenderMode") == "Single" and World.Status:GetAttribute("RenderMeshParts") == 4)
assert(World.Status:GetAttribute("RenderChunks") == 4 and World.Status:GetAttribute("RenderVisualParts") == 4)
assert(string.find(Control.Output[2], "MeshParts: 4 | Visual: 4 | Colliders: 4", 1, true))
assert(string.find(Control.Output[2], "[Earth] Renderer: Single", 1, true))
assert(string.find(Control.Output[2], "Requests: 13", 1, true))
assert(string.find(Control.Output[2], "Fetch: 1.25s", 1, true))
assert(string.find(Control.Output[2], "[Earth] Build profile | Chunks: 4 | Total: 4.0ms", 1, true))
assert(World.Status:GetAttribute("BuildProfileChunks") == 4)
assert(World.Status:GetAttribute("BuildProfileOtherMilliseconds") == 4)
assert(World.Status:GetAttribute("BuildProfileTotalMilliseconds") == World.Status:GetAttribute("BuildMilliseconds"))
assert(string.find(Control.Output[2], "[Earth] Compute profile | Computed chunks: 4 | Mesh cache hits: 0\nTotal: 4.0ms", 1, true))
assert(World.Status:GetAttribute("ComputeProfileChunks") == 4)
assert(World.Status:GetAttribute("ComputeProfileOtherMilliseconds") == 4)
assert(World.Status:GetAttribute("ComputeProfileTotalMilliseconds") == World.Status:GetAttribute("ComputeMilliseconds"))
assert(World.Status:GetAttribute("ComputeBudgetMilliseconds") == 3 and World.Status:GetAttribute("BudgetMilliseconds") == 1.5)
assert(string.find(Control.Output[2], "[Earth] Budget targets | Compute: 3.0ms | Build/fetch: 1.5ms", 1, true))
assert(string.find(Control.Output[2], "[Earth] Resolution | Mesh: 120 m | DEM: 120 m", 1, true))
assert(World.Status:GetAttribute("ElevationSpacingMeters") == 120)
print("PASS regeneration stages privately and replaces the previous world after success")
print("PASS a Single generation override replaces Grouped without changing the preferred initial settings")
print("PASS each successful generation prints one copyable summary matching the final status values")

Previous = World.Active
Control.Fail = true
World:Generate()
Until(function() return World.Status:GetAttribute("State") == "Failed" end)
assert(World.Active == Previous and not Previous.Destroyed and Control.Staging.Destroyed)
assert(#Control.Output == 2)
assert(World.Status:GetAttribute("ProfileBuild") == false and World.Status:GetAttribute("BuildProfileChunks") == 0)
assert(World.Status:GetAttribute("BuildProfileOtherMilliseconds") == 0)
assert(World.Status:GetAttribute("ProfileCompute") == false and World.Status:GetAttribute("ComputeProfileChunks") == 0)
assert(World.Status:GetAttribute("ComputeProfileOtherMilliseconds") == 0)
assert(World.Status:GetAttribute("RenderMode") == "Grouped" and World.Status:GetAttribute("RenderMeshParts") == 3)
assert(World.Status:GetAttribute("RenderChunks") == 1)
assert(World.Status:GetAttribute("ComputeBudgetMilliseconds") == 1.5 and World.Status:GetAttribute("BudgetMilliseconds") == 1.5)
assert(World.Status:GetAttribute("CollisionFidelity") == "PreciseConvexDecomposition")
assert(World.Status:GetAttribute("ElevationSpacingMeters") == 30)
World:Destroy()
print("PASS failed replacement preserves the previous terrain")

World, Control = Harness()
Control.Fail = true
World:Generate({ProfileBuild = true, ProfileCompute = true})
Until(function() return World.Status:GetAttribute("State") == "Failed" end)
assert(World.Active == Control.Staging and not World.Active.Destroyed and World.Active:GetAttribute("Incomplete"))
assert(#Control.Output == 0)
assert(World.Status:GetAttribute("BuildProfileChunks") == 1)
assert(World.Status:GetAttribute("ComputeProfileChunks") == 1)
World:Destroy()
print("PASS failed initial generation retains completed ground")

World, Control = Harness()
Control.Release = false
World:Generate({ProfileBuild = true, ProfileCompute = true, CollisionFidelity = "Default"})
Until(function() return Control.Started end)
Previous = Control.Staging
World:Generate({ProfileBuild = true, ProfileCompute = true})
assert(World.Active == Previous and not Previous.Destroyed)
assert(#Control.Output == 0)
Control.Release = true
Until(function() return World.Status:GetAttribute("State") == "Ready" end)
assert(Previous.Destroyed and World.Active ~= Previous)
assert(#Control.Output == 1 and string.find(Control.Output[1], "[Earth] Ready | Generation 2", 1, true))
assert(World.Status:GetAttribute("BuildProfileChunks") == 4)
assert(World.Status:GetAttribute("ComputeProfileChunks") == 4)
assert(World.Status:GetAttribute("CollisionFidelity") == "PreciseConvexDecomposition")
assert(string.find(Control.Output[1], "Collision PreciseConvexDecomposition", 1, true))
assert(not string.find(Control.Output[1], "Collision Default", 1, true))
World:Destroy()
print("PASS cancelling initial loading retains ground until the replacement succeeds")
print("PASS profile summaries are once-only, reset per generation, and exclude failed/cancelled builds")
print("PASS collision diagnostics follow each generation without stale cancelled-run labels")

World, Control = Harness()
Control.Water = {Bodies = {{Id = "way/1"}}, Skipped = {}, Attribution = "OpenStreetMap contributors"}
local WetSettings = {Provider = "Http", TileServiceMode = "OnDemand", TileServiceUrl = "https://terrain.example",
	RegionRadiusMeters = 2000, ChunkSizeMeters = 1920, SampleSpacingMeters = 120, TileBatchSize = 2, WaterMode = "Lakes"}
World:Generate(WetSettings)
Until(function() return World.Status:GetAttribute("State") == "Ready" end)
assert(World.Status:GetAttribute("WaterTriangles") == 12 and World.Status:GetAttribute("WaterBodies") == 1)
assert(World.Status:GetAttribute("WaterAttribution") == Control.Water.Attribution)
assert(string.find(Control.Output[1], "Water surface triangles: 12 | Solid / walkable", 1, true))
assert(World.Status:GetAttribute("ShorelineBlendMeters") == 120)
assert(string.find(Control.Output[1], "Shoreline transition: 120 m", 1, true))
Control.Water, Control.Fail = nil, true
local DrySettings = table.clone(WetSettings)
DrySettings.WaterMode = "None"
World:Generate(DrySettings)
Until(function() return World.Status:GetAttribute("State") == "Failed" end)
assert(World.Status:GetAttribute("WaterAttribution") == "OpenStreetMap contributors", "A failed replacement hid visible water credits")
Control.Fail = false
World:Generate(DrySettings)
Until(function() return World.Status:GetAttribute("State") == "Ready" end)
assert(World.Status:GetAttribute("WaterAttribution") == "" and World.Status:GetAttribute("WaterTriangles") == 0)
World:Destroy()
print("PASS water counts reset and credits persist with retained terrain until a successful dry replacement")

World, Control = Harness()
Control.Appearance = {Attribution = "ESA WorldCover / CC-BY 4.0", LandCover = "WorldCover", Imagery = "Sentinel-2",
	PreparationMilliseconds = 10, SampleCount = 100, LandCoverValidSamples = 99, ImageryValidSamples = 95}
local ColoredSettings = table.clone(DrySettings)
ColoredSettings.AppearanceMode = "Dual"
Control.AppearanceCounts = {WaterImageryFaces = 1, WaterInterpolatedFaces = 2, WaterPaletteFaces = 1}
World:Generate(ColoredSettings)
Until(function() return World.Status:GetAttribute("State") == "Ready" end)
assert(World.Status:GetAttribute("AppearanceAttribution") == Control.Appearance.Attribution)
assert(string.find(Control.Output[1], "[Earth] Appearance: Dual", 1, true))
assert(string.find(Control.Output[1], "land cover 99.0% | RGB 95.0%", 1, true))
assert(World.Status:GetAttribute("AppearanceWaterImageryFaces") == World.Status:GetAttribute("ReadyChunks"))
assert(World.Status:GetAttribute("AppearanceWaterPaletteFaces") == World.Status:GetAttribute("ReadyChunks"))
assert(World.Status:GetAttribute("AppearanceWaterInterpolatedFaces") == World.Status:GetAttribute("ReadyChunks") * 2)
assert(string.find(Control.Output[1], "Water RGB/fill/blue:", 1, true))
Control.AppearanceCounts = nil
Control.Appearance, Control.Fail = nil, true
World:Generate(DrySettings)
Until(function() return World.Status:GetAttribute("State") == "Failed" end)
assert(World.Status:GetAttribute("AppearanceAttribution") == "ESA WorldCover / CC-BY 4.0")
Control.Fail = false
World:Generate(DrySettings)
Until(function() return World.Status:GetAttribute("State") == "Ready" end)
assert(World.Status:GetAttribute("AppearanceAttribution") == "")
assert(World.Status:GetAttribute("AppearanceWaterImageryFaces") == 0)
assert(World.Status:GetAttribute("AppearanceWaterPaletteFaces") == 0)
assert(World.Status:GetAttribute("AppearanceWaterInterpolatedFaces") == 0)
World:Destroy()
print("PASS appearance provenance stays visible with retained terrain and clears only after successful replacement")

World, Control = Harness()
World:Generate({CompactLogs = true, ProfileBuild = true, ProfileCompute = true})
Until(function() return World.Status:GetAttribute("State") == "Ready" end)
assert(#Control.Output == 1, "Compact diagnostics must print as one block")
assert(string.find(Control.Output[1], "[Earth] Ready #1", 1, true))
assert(string.find(Control.Output[1], "[Build ms]", 1, true))
assert(string.find(Control.Output[1], "[Compute ms]", 1, true))
assert(string.find(Control.Output[1], "phases exclude waits, not CPU", 1, true))
local Lines = 0
for Line in string.gmatch(Control.Output[1], "[^\n]+") do
	Lines += 1
	assert(#Line <= 100, "Compact summary line risks screenshot wrapping: " .. Line)
end
assert(Lines <= 20, "Basic compact summary remains too tall")
World:Destroy()
print("PASS compact diagnostics fit one bounded block while full format remains selectable")

World,Control=Harness()
Written={}
Control.WorkerPayload={CandidatePayload="[]",GroundPayload='{"Schema":2,"Triangles":[],"References":[]}',Count=1,
 DensityCounts={["1"]=1,["2"]=1,["4"]=1,["8"]=1},Milliseconds=5}
World:Generate({Provider="Http",TileServiceMode="OnDemand",TileServiceUrl="https://terrain.example",
 RegionRadiusMeters=2000,ChunkSizeMeters=1920,SampleSpacingMeters=120,TileBatchSize=2,AppearanceMode="Dual",FoliageEnabled=true})
Until(function() return World.Status:GetAttribute("State")=="Ready" end)
local ReadyCount = World.Status:GetAttribute("ReadyChunks")
assert(#Written==ReadyCount*2)
for Index=1,#Written,2 do
 assert(Written[Index].Payload==Control.WorkerPayload.CandidatePayload and Written[Index+1].Payload==Control.WorkerPayload.GroundPayload)
end
for _, Density in {1,2,4,8} do assert(World.Status:GetAttribute("FoliageCandidates"..Density.."x")==ReadyCount) end
assert(World.Status:GetAttribute("FoliageDataBytes")==ReadyCount*(#Control.WorkerPayload.CandidatePayload+#Control.WorkerPayload.GroundPayload))
World:Destroy()
print("PASS worker JSON publishes unchanged with exact byte/density counts, no main-thread plan or JSON encoding")

World,Control=Harness()
Written={}
Control.WorkerPayload={CandidatePayload="[]",GroundPayload='{"Schema":2,"Triangles":[],"References":[]}',CanopyPayload='{"Version":1,"Triangles":[]}',Count=0,
 DensityCounts={["1"]=0,["2"]=0,["4"]=0,["8"]=0},Milliseconds=5}
World:Generate({Provider="Http",TileServiceMode="OnDemand",TileServiceUrl="https://terrain.example",
 RegionRadiusMeters=2000,ChunkSizeMeters=1920,SampleSpacingMeters=120,TileBatchSize=2,AppearanceMode="Dual",FoliageEnabled=true,FoliageForestRegion=true})
Until(function() return World.Status:GetAttribute("State")=="Ready" end)
ReadyCount=World.Status:GetAttribute("ReadyChunks")
assert(#Written==ReadyCount*3)
local ExpectedBytes=0
for Index=1,#Written,3 do
 assert(Written[Index+2].Payload==Control.WorkerPayload.CanopyPayload)
 for I=Index,Index+2 do ExpectedBytes+=#Written[I].Payload end
end
assert(World.Status:GetAttribute("FoliageDataBytes")==ExpectedBytes)
World:Destroy()
print("PASS regional worker support payload publishes once per ready chunk with exact combined byte counts")

World,Control=Harness()
Control.Release=false
World:Generate({Provider="Http",TileServiceMode="OnDemand",TileServiceUrl="https://terrain.example",
 RegionRadiusMeters=2000,ChunkSizeMeters=1920,SampleSpacingMeters=120,TileBatchSize=2})
Until(function() return Control.Started end)
local PausedElapsed=World.Status:GetAttribute("ElapsedSeconds")
Task.wait(0.55)
assert(World.Status:GetAttribute("ElapsedSeconds")>PausedElapsed)
assert(World.Status:GetAttribute("HttpRequests")==13 and World.Status:GetAttribute("ReadyChunks")==0)
assert(World.Status:GetAttribute("WaterPreparationPhase")=="Idle" and World.Status:GetAttribute("WaterPreparationTotalMilliseconds")==0)
Control.Release=true
Until(function() return World.Status:GetAttribute("State")=="Ready" end)
local CompletedElapsed=World.Status:GetAttribute("ElapsedSeconds")
Task.wait(0.55)
assert(World.Status:GetAttribute("ElapsedSeconds")==CompletedElapsed, "Completed generation must stop ticking")
World:Destroy()
print("PASS elapsed/HTTP progress ticks while work waits and stops after completion")

World,Control=Harness()
Control.Release=false
World:Generate()
Until(function() return Control.Started end)
World:Destroy()
local CancelledElapsed=World.Status:GetAttribute("ElapsedSeconds")
Task.wait(0.55)
assert(World.Status:GetAttribute("ElapsedSeconds")==CancelledElapsed, "Cancelled generation must stop ticking")
print("PASS cancelling/destroying a generation prevents later progress ticks")
