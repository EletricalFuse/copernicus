--!strict

local FileSystem = require("@lune/fs")
local Luau = require("@lune/luau")
local Task = require("@lune/task")

local function Load(Name, Environment)
	return Luau.load(FileSystem.readFile("ServerScriptService/EarthServer/" .. Name .. ".luau"), {
		debugName   = Name,
		environment = Environment,
	})()
end

local function Near(Actual, Expected)
	assert(math.abs(Actual - Expected) < 1e-7, string.format("%g differs from %g", Actual, Expected))
end

local Now = 0
local Clock = {clock = function() return Now end}
local Profiler = Load("BuildProfiler", {os = Clock})
local Profile = Profiler.New(Now)
Now += 0.002
Profile:SetPhase("Vertices")
Now += 0.003
Now += 0.020
Profile:RecordYield(20)
Now += 0.004
Profile:SetPhase("Bake")
Now += 0.030
local Sample = Profile:Finish(Now)
Near(Sample.TotalMilliseconds, 59)
Near(Sample.Milliseconds.Other, 2)
Near(Sample.Milliseconds.Vertices, 7)
Near(Sample.Milliseconds.Bake, 30)
Near(Sample.YieldMilliseconds, 20)
assert(Sample.YieldCount == 1)
local Sum = Sample.YieldMilliseconds
for _, Milliseconds in Sample.Milliseconds do Sum += Milliseconds end
Near(Sum, Sample.TotalMilliseconds)
assert(not pcall(Profile.Finish, Profile, Now))
assert(not pcall(Profile.SetPhase, Profile, "Faces"))
print("PASS build phase times reconcile exactly with total wall time without double-counting budget waits")

local Totals = Profiler.NewTotals()
Profiler.Add(Totals, Sample, "first")
Profiler.Add(Totals, Sample, "second")
Near(Totals.TotalMilliseconds, 118)
Near(Totals.Milliseconds.Vertices, 14)
assert(Totals.Chunks == 2 and Totals.YieldCount == 2 and Totals.SlowestTile == "first")
local Attributes = {}
local Status = {SetAttribute = function(_, Name, Value) Attributes[Name] = Value end}
Profiler.Publish(Status, Totals)
Near(Attributes.BuildProfileTotalMilliseconds, 118)
Near(Attributes.BuildProfileVerticesMilliseconds, 14)
assert(Attributes.BuildProfileSlowestTile == "first")
assert(string.find(Profiler.Format(Totals), "Mean: 59.0ms", 1, true))
assert(string.find(Profiler.Format(Totals), "Budget yields: 40.0ms | Waits: 2", 1, true))
assert(string.find(Profiler.Format(Totals), "\nSlowest: 59.0ms | Chunk: first\n", 1, true))
local Display = Profiler.NewTotals()
for _ = 1, 384 do Profiler.Add(Display, Sample, "-10:-10@1920") end
for _, Line in string.split(Profiler.Format(Display), "\n") do
	assert(#Line <= 80, "Build profile line is too wide: " .. Line)
end
local Empty = Profiler.NewTotals()
Profiler.Publish(Status, Empty)
assert(Attributes.BuildProfileChunks == 0 and Attributes.BuildProfileSlowestTile == "")
assert(Attributes.BuildProfileVerticesMilliseconds == 0)
assert(string.find(Profiler.Format(Empty), "Mean: 0.0ms", 1, true))
assert(Totals.Chunks == 2)
print("PASS bounded aggregation, slowest chunk, formatting, and status reset are generation-local")

local Current = true
local Waits, Observed = 0, 0
local CancelOnWait = false
local Budget = Load("Budget", {
	os   = Clock,
	task = {wait = function()
		Waits += 1
		Now += 0.010
		if CancelOnWait then Current = false end
	end},
})
local Step = Budget.New(1.5, function() return Current end, function(Milliseconds)
	Observed += 1
	Near(Milliseconds, 10)
end)
Step()
assert(Waits == 0 and Observed == 0)
Now += 0.002
Step()
assert(Waits == 1 and Observed == 1)
Step()
assert(Waits == 1)
Step(true)
assert(Waits == 2 and Observed == 2)
Current = false
assert(not pcall(Step, true) and Waits == 2)
Current, CancelOnWait = true, true
assert(not pcall(Step, true) and Waits == 3 and Observed == 3)
print("PASS optional budget observer measures actual waits without changing thresholds or cancellation")

local RealProfiler = Load("BuildProfiler", {})
local ComputeProfiler = Load("ComputeProfiler", {})
local Modules = {Budget = Load("Budget", {task = Task}), BuildProfiler = RealProfiler}
local Scheduler = Load("ChunkScheduler", {script = {Parent = Modules}, require = function(Module) return Module end, task = Task})
local Tiles = {{Id = "first"}, {Id = "second"}, {Id = "third"}, {Id = "fourth"}}

for _, Mode in {{Build = false, Compute = false}, {Build = true, Compute = false},
	{Build = false, Compute = true}, {Build = true, Compute = true}} do
	local Enabled = Mode.Build
	local Samples = {}
	local Building, MaxBuilding, Computing, MaxComputing = 0, 0, 0, 0
	local Settings = {BudgetMilliseconds = 1.5, ProfileBuild = Enabled, ProfileCompute = Mode.Compute}
	local Provider = {GetTile = function(_, Tile, Checkpoint)
		Checkpoint(true)
		return {Tile = Tile}
	end}
	local Executor = {Concurrency = 2, Compute = function(_, Data, Checkpoint)
		local Profile = if Mode.Compute then ComputeProfiler.New(os.clock()) else nil
		Computing += 1
		MaxComputing = math.max(MaxComputing, Computing)
		if Profile then Profile:SetPhase("Points") end
		Checkpoint(true, if Profile then function(Milliseconds) Profile:RecordYield(Milliseconds) end else nil)
		Computing -= 1
		local Sample = if Profile then Profile:Finish(os.clock()) else nil
		return Data, if Sample then Sample.TotalMilliseconds else 0, Sample, {Token = Data.Tile.Id}
	end}
	local Builder = {Build = function(_, _, Checkpoint, ActiveProfile)
		assert((ActiveProfile ~= nil) == Enabled)
		Building += 1
		MaxBuilding = math.max(MaxBuilding, Building)
		if ActiveProfile then ActiveProfile:SetPhase("Vertices") end
		Checkpoint(true)
		if ActiveProfile then ActiveProfile:SetPhase("Bake") end
		Task.wait(0.002)
		Building -= 1
		return {Destroy = function() end}, {Token = "render"}
	end}
	Scheduler.Run(Tiles, Provider, Executor, Builder, Settings, {}, function() return true end,
		function(Phase, TileId, _, ComputeMilliseconds, BuildMilliseconds, BuildSample, ComputeSample, RenderSample, FoliageResult)
			if Phase ~= "ChunkReady" then return end
			assert(RenderSample.Token == "render" and FoliageResult.Token == TileId)
			assert((BuildSample ~= nil) == Enabled)
			assert((ComputeSample ~= nil) == Mode.Compute)
			if ComputeSample then
				Near(ComputeMilliseconds, ComputeSample.TotalMilliseconds)
				assert(ComputeSample.YieldCount == 1 and ComputeSample.WaitCounts.Points == 1)
				local Total = ComputeSample.YieldMilliseconds
				for _, Milliseconds in ComputeSample.Milliseconds do Total += Milliseconds end
				Near(Total, ComputeMilliseconds)
			end
			if BuildSample then
				Near(BuildMilliseconds, BuildSample.TotalMilliseconds)
				assert(BuildSample.YieldCount == 1, "Fetch, compute, or build-lock waits leaked into the profile")
				assert(BuildSample.Milliseconds.Bake >= 1)
				local Total = BuildSample.YieldMilliseconds
				for _, Milliseconds in BuildSample.Milliseconds do Total += Milliseconds end
				Near(Total, BuildMilliseconds)
			end
			Samples[TileId] = BuildSample or true
		end)
	assert(MaxBuilding == 1 and MaxComputing == 2)
	for _, Tile in Tiles do assert(Samples[Tile.Id]) end
end
print("PASS concurrent scheduler consumers keep independent profiles, exclude queue/fetch/compute waits, and retain serialized builds")

for _, Mode in {"Failed", "Cancelled"} do
	local Active, Destroyed, Reported = true, false, 0
	local Provider = {GetTile = function(_, Tile) return {Tile = Tile} end}
	local Executor = {Concurrency = 1, Compute = function(_, Data) return Data, 0 end}
	local Builder = {Build = function()
		if Mode == "Failed" then error("test build failure") end
		Active = false
		return {Destroy = function() Destroyed = true end}
	end}
	assert(not pcall(Scheduler.Run, Tiles, Provider, Executor, Builder, {BudgetMilliseconds = 1.5, ProfileBuild = true}, {},
		function() return Active end, function(Phase)
			if Phase == "ChunkReady" then Reported += 1 end
		end))
	assert(Reported == 0 and Destroyed == (Mode == "Cancelled"))
end
print("PASS failed or cancelled builds do not produce completed profile samples")

local Built = 0
assert(not pcall(Scheduler.Run, Tiles,
	{GetTile = function(_, Tile) return {Tile = Tile} end},
	{Concurrency = 1, Compute = function() return {Indices = {1, 2, 3, 1, 3, 4}}, 0 end},
	{Build = function() Built += 1; return {Destroy = function() end} end},
	{BudgetMilliseconds = 1.5, MaxTriangles = 3}, {}, function() return true end, function() end))
assert(Built == 1, "Refined triangle budget must fail before building the over-budget chunk")
print("PASS regional budget uses actual refined mesh triangles before publication")

Built = 0
assert(not pcall(Scheduler.Run, Tiles,
	{GetTile = function(_, Tile) return {Tile = Tile} end},
	{Concurrency = 1, Compute = function() return {Indices = {1, 2, 3, 1, 3, 4}}, 0 end},
	{Build = function() Built += 1; return {Destroy = function() end} end},
	{BudgetMilliseconds = 1.5, MaxTriangles = 6, RenderMode = "Grouped"}, {}, function() return true end, function() end))
assert(Built == 1, "Grouped visuals and collider must both count against the refined regional budget")
print("PASS grouped render copies count against the actual regional budget before the over-budget chunk is built")
