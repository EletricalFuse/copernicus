--!strict

local FileSystem = require("@lune/fs")
local Luau = require("@lune/luau")

local function Load(Path, Environment)
	return Luau.load(FileSystem.readFile(Path), {debugName = Path, environment = Environment})()
end

local function Near(Actual, Expected)
	assert(math.abs(Actual - Expected) < 1e-7, string.format("%g differs from %g", Actual, Expected))
end

local function Equal(First, Second)
	if type(First) ~= "table" then return First == Second end
	if type(Second) ~= "table" then return false end
	for Key, Value in First do if not Equal(Value, Second[Key]) then return false end end
	for Key in Second do if First[Key] == nil then return false end end
	return true
end

local Now = 0
local Clock = {clock = function() return Now end}
local Profiler = Load("ServerScriptService/EarthServer/ComputeProfiler.luau", {os = Clock})
local Profile = Profiler.New(Now)
Now += 0.002
Profile:SetPhase("Points")
Now += 0.003
Now += 0.020
Profile:RecordYield(20)
Now += 0.004
Profile:SetPhase("Triangulation")
Now += 0.030
local Sample = Profile:Finish(Now)
Near(Sample.TotalMilliseconds, 59)
Near(Sample.Milliseconds.Other, 2)
Near(Sample.Milliseconds.Points, 7)
Near(Sample.Milliseconds.Triangulation, 30)
Near(Sample.WaitMilliseconds.Points, 20)
assert(Sample.YieldCount == 1 and Sample.WaitCounts.Points == 1 and not Sample.CacheHit)

local function Reconciles(Value)
	local Total = Value.YieldMilliseconds
	local Waits, Count = 0, 0
	for _, Name in Profiler.Phases do
		assert(Value.Milliseconds[Name] >= -1e-7)
		Total += Value.Milliseconds[Name]
		Waits += Value.WaitMilliseconds[Name]
		Count += Value.WaitCounts[Name]
	end
	Near(Total, Value.TotalMilliseconds)
	Near(Waits, Value.YieldMilliseconds)
	assert(Count == Value.YieldCount)
end

Reconciles(Sample)
assert(not pcall(Profile.Finish, Profile, Now))
assert(not pcall(Profile.SetPhase, Profile, "Points"))
assert(not pcall(Profile.RecordYield, Profile, 1))
assert(not pcall(Profiler.New(Now).SetPhase, Profiler.New(Now), "Unknown"))
local Totals = Profiler.NewTotals()
Profiler.Add(Totals, Profiler.CacheHit(), "cached")
Profiler.Add(Totals, Sample, "first")
Profiler.Add(Totals, Sample, "second")
Reconciles(Totals)
assert(Totals.Chunks == 3 and Totals.CacheHits == 1 and Totals.SlowestTile == "first")
assert(string.find(Profiler.Format(Totals), "Computed chunks: 2 | Mesh cache hits: 1", 1, true))
assert(string.find(Profiler.Format(Totals), "Mean: 59.0ms", 1, true))
assert(string.find(Profiler.Format(Totals), "Points: 40.0ms / 2", 1, true))
assert(string.find(Profiler.Format(Totals), "\nSlowest: 59.0ms | Chunk: first\n", 1, true))
assert(string.find(Profiler.Format(Totals), "\nCacheWrite: 0.0ms / 0\nSynchronize: 0.0ms / 0\nOther: 0.0ms / 0", 1, true))
local Display = Profiler.NewTotals()
for _ = 1, 384 do Profiler.Add(Display, Sample, "-10:-10@1920") end
for _, Line in string.split(Profiler.Format(Display), "\n") do
	assert(#Line <= 80, "Compute profile line is too wide: " .. Line)
end
local Attributes = {}
local Status = {SetAttribute = function(_, Name, Value) Attributes[Name] = Value end}
Profiler.Publish(Status, Totals)
Near(Attributes.ComputeProfileTotalMilliseconds, 118)
Near(Attributes.ComputeProfilePointsWaitMilliseconds, 40)
assert(Attributes.ComputeProfilePointsWaitCount == 2 and Attributes.ComputeProfileCacheHits == 1)
local Empty = Profiler.NewTotals()
Profiler.Add(Empty, Profiler.CacheHit(), "cached")
assert(Empty.SlowestTile == "" and string.find(Profiler.Format(Empty), "Mean: 0.0ms", 1, true))
Profiler.Publish(Status, Profiler.NewTotals())
assert(Attributes.ComputeProfileChunks == 0 and Attributes.ComputeProfilePointsWaitCount == 0)
assert(Attributes.ComputeProfilePointsWaitMilliseconds == 0 and Attributes.ComputeProfileSlowestTile == "")
assert(Totals.Chunks == 3)
print("PASS compute phases, per-phase waits, cache hits, bounded totals, and reset reconcile without double counting")

local Current, CancelOnWait, FailMesher = true, false, false
local WaitCount, Synchronizations, MeshCalls = 0, 0, 0
local InParallel = false
local Task = {
	wait = function()
		WaitCount += 1
		Now += 0.010
		if CancelOnWait then Current = false end
	end,
	synchronize = function()
		InParallel = false
		Synchronizations += 1
		Now += 0.004
	end,
}
local Budget = Load("ServerScriptService/EarthServer/Budget.luau", {os = Clock, task = Task})
local Shared = {
	Types = {},
	TileMath = {CacheKey = function(Id, Tile) return Id .. Tile.Id end},
	TerrainMesher = {Build = function(Data, _, Checkpoint, ActiveProfile)
		MeshCalls += 1
		if ActiveProfile then ActiveProfile:SetPhase("Points") end
		Now += 0.002
		Checkpoint()
		if FailMesher then error("test mesher failure") end
		if ActiveProfile then ActiveProfile:SetPhase("Triangulation") end
		Now += 0.003
		Checkpoint()
		if ActiveProfile then ActiveProfile:SetPhase("Sampling") end
		Now += 0.001
		if ActiveProfile then ActiveProfile:SetPhase("Assembly") end
		Now += 0.001
		Checkpoint()
		return {Tile = Data.Tile}
	end},
}
local FoliageCalls = 0
local Modules = {Budget = Budget, ComputeProfiler = Profiler, FoliageTask = {
 Preload = function() assert(not InParallel, "Preload must run before parallel binding") end,
 Build = function(_, Settings, Biome, Step)
  if not Settings.FoliageEnabled then return nil end
  assert(Biome.Id == "test-biome")
  FoliageCalls += 1
  local Started = Now; Now += 0.006; Step()
  return {Candidates = {{"Pine", 1, 2, 3}}, Ground = {Schema = 2}, Milliseconds = (Now-Started)*1000}
 end,
}}
local Game = {GetService = function()
	return {WaitForChild = function() return Shared end}
end}
local function Identity(Value) assert(not InParallel, "No require calls in a parallel phase"); return Value end
local Worker = Load("ServerScriptService/EarthServer/Worker.luau", {
	script  = {Parent = Modules},
	require = Identity,
	game    = Game,
	os      = Clock,
	task    = Task,
})

local function NewInstance(ClassName)
	local Properties = {ClassName = ClassName, Children = {}, Listeners = {}, Destroyed = false}
	local Object
	Object = setmetatable({}, {
		__index = Properties,
		__newindex = function(_, Name, Value)
			Properties[Name] = Value
			if Name == "Parent" and Value then Value.Children[Object.Name] = Object end
			if Name == "Enabled" and Value then Worker.Start(Object.Parent) end
		end,
	})
	Properties.WaitForChild = function(_, Name) return Properties.Children[Name] end
	Properties.SetAttribute = function() end
	Properties.Destroy = function() Properties.Destroyed = true end
	Properties.Clone = function() return NewInstance(ClassName) end
	Properties.BindToMessageParallel = function(_, _, Callback) Properties.Callback = Callback end
	Properties.SendMessage = function(_, _, ...) InParallel = true; Properties.Callback(...); InParallel = false end
	Properties.Fire = function(_, ...)
		for _, Listener in Properties.Listeners do
			if Listener.Connected then Listener.Callback(...) end
		end
	end
	Properties.Event = {Connect = function(_, Callback)
		local Listener = {Connected = true, Callback = Callback}
		table.insert(Properties.Listeners, Listener)
		return {Disconnect = function() Listener.Connected = false end}
	end}
	return Object
end

local Executor = Load("ServerScriptService/EarthServer/Executor.luau", {
	script   = {Parent = Modules},
	require  = Identity,
	game     = Game,
	os       = Clock,
	task     = Task,
	Instance = {new = NewInstance},
})
local Data = {Grid = {Id = "fixture"}, Tile = {Id = "tile"}}

for _, Case in {
	{Executor = "Serial", Budget = 1.5}, {Executor = "Serial", Budget = 3},
	{Executor = "Actors", Budget = 1.5}, {Executor = "Actors", Budget = 3},
} do
	local Mode = Case.Executor
	local ExpectedWaits = if Case.Budget == 1.5 then 3 else 1
	for _, Enabled in {false, true} do
		Current, CancelOnWait, FailMesher = true, false, false
		local Values = {}
		local Cache = {
			Get = function(_, Key) return Values[Key] end,
			Set = function(_, Key, Mesh) Now += 0.004; Values[Key] = Mesh end,
		}
		local Settings = {
			Executor                  = Mode,
			ProfileCompute            = Enabled,
			BudgetMilliseconds        = 1.5,
			ComputeBudgetMilliseconds = Case.Budget,
			WorkerCount               = 2,
			WorkerTimeoutSeconds      = 30,
		}
		local Runner = Executor.New(Settings, NewInstance("Script"), NewInstance("Folder"), function() return Current end, Cache)
		local Observed = 0
		local Step = Budget.New(1.5, function() return Current end, function() Observed += 1 end)
		local Mesh, Elapsed, Result = Runner:Compute(Data, Step)
		assert(Mesh.Tile == Data.Tile and (Result ~= nil) == Enabled)
		Near(Elapsed, (if Mode == "Serial" then 11 else 7) + ExpectedWaits * 10)
		if Result then
			Reconciles(Result)
			Near(Result.TotalMilliseconds, Elapsed)
			Near(Result.Milliseconds.Points, 2)
			Near(Result.Milliseconds.Triangulation, 3)
			Near(Result.Milliseconds.Sampling, 1)
			Near(Result.Milliseconds.Assembly, 1)
			Near(Result.Milliseconds.CacheWrite, if Mode == "Serial" then 4 else 0)
			Near(Result.Milliseconds.Synchronize, 0)
			assert(Result.YieldCount == ExpectedWaits and Result.WaitCounts.Triangulation == 1)
			assert(Result.WaitCounts.Points == (if Case.Budget == 1.5 then 1 else 0))
			assert(Result.WaitCounts.Assembly == (if Case.Budget == 1.5 then 1 else 0) and not Result.CacheHit)
		end
		assert(Observed == (if Mode == "Serial" then ExpectedWaits else 1))
		local Calls = MeshCalls
		local Cached, CachedElapsed, CachedSample = Runner:Compute(Data, Step)
		assert(Cached == Mesh and CachedElapsed == 0 and MeshCalls == Calls)
		assert((CachedSample ~= nil) == Enabled)
		if CachedSample then
			Reconciles(CachedSample)
			assert(CachedSample.CacheHit and CachedSample.TotalMilliseconds == 0 and CachedSample.YieldCount == 0)
		end
		Values = {}
		FailMesher = true
		assert(not pcall(Runner.Compute, Runner, Data, Step) and next(Values) == nil)
		FailMesher = false
		if Mode == "Serial" then
			CancelOnWait = true
			assert(not pcall(Runner.Compute, Runner, Data, Step) and next(Values) == nil)
		end
		Runner:Destroy()
		assert(Runner.Destroyed)
	end
end
assert(Synchronizations > 0)
for _, Mode in {"Serial", "Actors"} do
 Current, CancelOnWait, FailMesher = true, false, false
 local Values = {}
 local Settings = {Executor=Mode, WorkerCount=2, WorkerTimeoutSeconds=30, ComputeBudgetMilliseconds=3,
  ProfileCompute=true, FoliageEnabled=true}
 local Runner = Executor.New(Settings, NewInstance("Script"), NewInstance("Folder"), function() return Current end,
  {Get=function(_, Key) return Values[Key] end, Set=function(_, Key, Mesh) Values[Key]=Mesh end}, {Id="test-biome"})
 local Step = Budget.New(1.5, function() return Current end)
 local Before = FoliageCalls
 local Mesh, Elapsed, Sample, Foliage = Runner:Compute(Data, Step)
 assert(FoliageCalls == Before+1 and Foliage.Ground.Schema == 2)
 Reconciles(Sample); Near(Elapsed, Sample.TotalMilliseconds)
 Near(Elapsed, 17) -- Terrain only: 7 ms work + one 10 ms yield, foliage excluded.
 local Calls = MeshCalls
 local Cached, CachedElapsed, _, Replanned = Runner:Compute(Data, Step)
 assert(Cached == Mesh and CachedElapsed == 0 and MeshCalls == Calls and Replanned and FoliageCalls == Before+2)
 Runner:Destroy()
end
print("PASS worker foliage result/biome forwarding, preload boundary, terrain-only timing and foliage replan on mesh cache hits")
print("PASS Serial and mocked Actor compute budgets work independently of profiling, preserving cache, cancellation, and errors")

Current, CancelOnWait = true, false
local DefaultCalls, LocalCalls = 0, 0
local Step = Budget.New(1.5, function() return Current end, function() DefaultCalls += 1 end)
local function Observe(Milliseconds) Near(Milliseconds, 10); LocalCalls += 1 end
Step(false, Observe)
assert(DefaultCalls == 0 and LocalCalls == 0)
Step(true, Observe)
Step(true)
assert(DefaultCalls == 2 and LocalCalls == 1)
CancelOnWait = true
assert(not pcall(Step, true, Observe))
assert(DefaultCalls == 3 and LocalCalls == 2)
print("PASS per-call budget observers measure only actual waits, do not leak, and retain cancellation")

Current, CancelOnWait = true, false
local IsolatedWaits = 0
local BuildStep = Budget.New(1.5, function() return Current end, function() IsolatedWaits += 1 end)
Now += 0.002
BuildStep(false, nil, 3)
assert(IsolatedWaits == 0)
BuildStep()
assert(IsolatedWaits == 1, "The compute limit leaked into building or reset its clock")
Now += 0.002
BuildStep(false, nil, 3)
assert(IsolatedWaits == 1)
Now += 0.002
BuildStep(false, nil, 3)
assert(IsolatedWaits == 2, "The compute clock reset between checkpoints")
Now += 0.002
BuildStep()
assert(IsolatedWaits == 3, "Build/fetch did not retain the 1.5 ms budget")
BuildStep(true, nil, 3)
assert(IsolatedWaits == 4, "Forced yields must ignore the compute threshold")
Current = false
assert(not pcall(BuildStep, false, nil, 3) and IsolatedWaits == 4)
print("PASS compute overrides are per-call, preserve the shared clock, and leave build/fetch and forced yields unchanged")

local Loaded = {}
local function Node(Path)
	return setmetatable({Path = Path}, {
		__index = function(_, Name)
			if Name == "Parent" then return Node(string.match(Path, "^(.*)/[^/]+$") or "") end
			return Node(Path .. "/" .. Name)
		end,
	})
end
local LoadModule
LoadModule = function(Reference)
	local Path = if type(Reference) == "string" then Reference else Reference.Path .. ".luau"
	if Loaded[Path] then return Loaded[Path] end
	Loaded[Path] = Load(Path, {
		script  = Node(string.gsub(Path, "%.luau$", "")),
		require = LoadModule,
		os      = Clock,
	})
	return Loaded[Path]
end
local Config = LoadModule("ReplicatedStorage/EarthShared/Config.luau")
local TileMath = LoadModule("ReplicatedStorage/EarthShared/TileMath.luau")
local Mesher = LoadModule("ReplicatedStorage/EarthShared/TerrainMesher.luau")
local Grid = LoadModule("ServerStorage/EarthData/Rainier.luau")
assert(Config.Defaults.ProfileCompute == false)
assert(not pcall(Config.Resolve, {ProfileCompute = "yes"}))
assert(Config.Defaults.ComputeBudgetMilliseconds == 1.5 and Config.Defaults.BudgetMilliseconds == 1.5)
local Tuned = Config.Resolve({ComputeBudgetMilliseconds = 3})
assert(Tuned.ComputeBudgetMilliseconds == 3 and Tuned.BudgetMilliseconds == 1.5)
assert(Config.Resolve({BudgetMilliseconds = 3}).ComputeBudgetMilliseconds == 1.5)
assert(Config.Resolve({ComputeBudgetMilliseconds = 8}).ComputeBudgetMilliseconds == 8)
for _, Value in {0, -1, 8.1, math.huge, 0 / 0, "3"} do
	assert(not pcall(Config.Resolve, {ComputeBudgetMilliseconds = Value}))
end
local Presets = LoadModule("ReplicatedStorage/EarthShared/TestPresets.luau")
local Preset = Presets.Get()
local OnDemand = Presets.GetOnDemand("https://example.com", 46.0207, 7.7491, 20000)
assert(OnDemand.ComputeBudgetMilliseconds == Preset.ComputeBudgetMilliseconds)
assert(OnDemand.BudgetMilliseconds == Preset.BudgetMilliseconds)
print("PASS compute budget defaults, bounds, type checks, independence, and on-demand preset propagation")

local ReferenceMeshes, ReferenceWaits = {}, {}
for _, Case in {
	{Mesher = "Grid", Budget = 1.5}, {Mesher = "Grid", Budget = 3},
	{Mesher = "Irregular", Budget = 1.5}, {Mesher = "Irregular", Budget = 3},
} do
	local Mode = Case.Mesher
	local Baseline, BaselineChecks, BaselineWaits
	for _, Enabled in {false, true} do
		Current, CancelOnWait = true, false
		local Settings = Config.Resolve({Mesher = Mode, SampleSpacingMeters = 60,
			ProfileCompute = Enabled, ComputeBudgetMilliseconds = Case.Budget})
		local Tile = TileMath.Plan(Settings)[1]
		local Region = {Tile = Tile, Grid = Grid}
		local ActiveProfile = if Enabled then Profiler.New(Now) else nil
		local WaitsBefore, Checks = WaitCount, 0
		local BudgetStep = Budget.New(1.5, function() return true end, if ActiveProfile then function(Milliseconds)
			ActiveProfile:RecordYield(Milliseconds)
		end else nil)
		local function Checkpoint()
			Checks += 1
			Now += 0.0002
			BudgetStep(false, nil, Settings.ComputeBudgetMilliseconds)
		end
		local Mesh = Mesher.Build(Region, Settings, Checkpoint, ActiveProfile)
		if ActiveProfile then
			local Result = ActiveProfile:Finish(Now)
			Reconciles(Result)
			assert(Result.Milliseconds.Points > 0 and Result.Milliseconds.Triangulation > 0)
			assert(Result.Milliseconds.Sampling > 0 and Result.Milliseconds.Assembly > 0)
			assert(Equal(Mesh, Baseline) and Checks == BaselineChecks and WaitCount - WaitsBefore == BaselineWaits)
		else
			Baseline, BaselineChecks, BaselineWaits = Mesh, Checks, WaitCount - WaitsBefore
			if Case.Budget == 1.5 then
				ReferenceMeshes[Mode], ReferenceWaits[Mode] = Mesh, BaselineWaits
			else
				assert(Equal(Mesh, ReferenceMeshes[Mode]) and BaselineWaits < ReferenceWaits[Mode])
			end
		end
		assert(TileMath.CacheKey(Grid.Id, Tile, Settings) == TileMath.CacheKey(Grid.Id, Tile,
			Config.Resolve({Mesher = Mode, SampleSpacingMeters = 60, ProfileCompute = not Enabled})))
	end
end
print("PASS real Grid and Irregular geometry/cache keys stay identical as the 3 ms compute budget reduces simulated waits")
