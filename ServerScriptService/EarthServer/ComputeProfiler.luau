--!strict

local ComputeProfiler = {}
ComputeProfiler.__index = ComputeProfiler

ComputeProfiler.Phases = table.freeze({
	"Points", "Triangulation", "Water", "Sampling", "Assembly", "Appearance", "CacheWrite", "Synchronize", "Other",
})

local function NewTimings()
	local Timings = {}
	for _, Name in ComputeProfiler.Phases do
		Timings[Name] = 0
	end
	return Timings
end

function ComputeProfiler.New(Started)
	return setmetatable({
		Started           = Started,
		PhaseStarted      = Started,
		Phase             = "Other",
		Milliseconds      = NewTimings(),
		WaitMilliseconds  = NewTimings(),
		WaitCounts        = NewTimings(),
		YieldMilliseconds = 0,
		YieldCount        = 0,
		Finished          = false,
	}, ComputeProfiler)
end

function ComputeProfiler:SetPhase(Name)
	assert(not self.Finished and self.Milliseconds[Name] ~= nil, "Invalid compute profiling phase")
	local Now = os.clock()
	self.Milliseconds[self.Phase] += (Now - self.PhaseStarted) * 1000
	self.PhaseStarted = Now
	self.Phase = Name
end

function ComputeProfiler:RecordYield(Milliseconds)
	assert(not self.Finished, "Compute profile has already finished")
	self.Milliseconds[self.Phase] -= Milliseconds
	self.WaitMilliseconds[self.Phase] += Milliseconds
	self.WaitCounts[self.Phase] += 1
	self.YieldMilliseconds += Milliseconds
	self.YieldCount += 1
end

function ComputeProfiler:Finish(Finished, CacheHit)
	assert(not self.Finished, "Compute profile has already finished")
	self.Milliseconds[self.Phase] += (Finished - self.PhaseStarted) * 1000
	self.Finished = true
	return {
		TotalMilliseconds = (Finished - self.Started) * 1000,
		Milliseconds      = self.Milliseconds,
		WaitMilliseconds  = self.WaitMilliseconds,
		WaitCounts        = self.WaitCounts,
		YieldMilliseconds = self.YieldMilliseconds,
		YieldCount        = self.YieldCount,
		CacheHit          = CacheHit == true,
	}
end

function ComputeProfiler.CacheHit()
	local Now = os.clock()
	return ComputeProfiler.New(Now):Finish(Now, true)
end

function ComputeProfiler.NewTotals()
	return {
		Chunks            = 0,
		CacheHits         = 0,
		TotalMilliseconds = 0,
		Milliseconds      = NewTimings(),
		WaitMilliseconds  = NewTimings(),
		WaitCounts        = NewTimings(),
		YieldMilliseconds = 0,
		YieldCount        = 0,
		MaxMilliseconds   = 0,
		SlowestTile       = "",
	}
end

function ComputeProfiler.Add(Totals, Sample, TileId)
	Totals.Chunks += 1
	if Sample.CacheHit then Totals.CacheHits += 1 end
	Totals.TotalMilliseconds += Sample.TotalMilliseconds
	Totals.YieldMilliseconds += Sample.YieldMilliseconds
	Totals.YieldCount += Sample.YieldCount
	for _, Name in ComputeProfiler.Phases do
		Totals.Milliseconds[Name] += Sample.Milliseconds[Name]
		Totals.WaitMilliseconds[Name] += Sample.WaitMilliseconds[Name]
		Totals.WaitCounts[Name] += Sample.WaitCounts[Name]
	end
	if not Sample.CacheHit and (Totals.SlowestTile == "" or Sample.TotalMilliseconds > Totals.MaxMilliseconds) then
		Totals.MaxMilliseconds = Sample.TotalMilliseconds
		Totals.SlowestTile = TileId
	end
end

function ComputeProfiler.Publish(Status, Totals)
	Status:SetAttribute("ComputeProfileChunks", Totals.Chunks)
	Status:SetAttribute("ComputeProfileCacheHits", Totals.CacheHits)
	Status:SetAttribute("ComputeProfileTotalMilliseconds", Totals.TotalMilliseconds)
	Status:SetAttribute("ComputeProfileYieldMilliseconds", Totals.YieldMilliseconds)
	Status:SetAttribute("ComputeProfileYieldCount", Totals.YieldCount)
	Status:SetAttribute("ComputeProfileMaxMilliseconds", Totals.MaxMilliseconds)
	Status:SetAttribute("ComputeProfileSlowestTile", Totals.SlowestTile)
	for _, Name in ComputeProfiler.Phases do
		Status:SetAttribute("ComputeProfile" .. Name .. "Milliseconds", Totals.Milliseconds[Name])
		Status:SetAttribute("ComputeProfile" .. Name .. "WaitMilliseconds", Totals.WaitMilliseconds[Name])
		Status:SetAttribute("ComputeProfile" .. Name .. "WaitCount", Totals.WaitCounts[Name])
	end
end

function ComputeProfiler.Format(Totals)
	local Times = Totals.Milliseconds
	local Computed = Totals.Chunks - Totals.CacheHits
	local Waits = {}
	for _, Name in ComputeProfiler.Phases do
		table.insert(Waits, string.format("%s: %.1fms / %d", Name, Totals.WaitMilliseconds[Name], Totals.WaitCounts[Name]))
	end
	return string.format(
		"[Earth] Compute profile | Computed chunks: %d | Mesh cache hits: %d"
			.. "\nTotal: %.1fms | Mean: %.1fms"
			.. "\nSlowest: %.1fms | Chunk: %s"
			.. "\nSummed chunk wall time; phase times exclude budget waits (not CPU):"
			.. "\nPoints: %.1fms | Triangulation: %.1fms | Sampling: %.1fms"
			.. "\nWater refinement: %.1fms"
			.. "\nAppearance sampling: %.1fms"
			.. "\nAssembly: %.1fms | Cache write: %.1fms"
			.. "\nSynchronize: %.1fms | Other: %.1fms"
			.. "\nBudget yields: %.1fms | Waits: %d"
			.. "\nBudget waits by phase (time / count):\n%s",
		Computed,
		Totals.CacheHits,
		Totals.TotalMilliseconds,
		if Computed > 0 then Totals.TotalMilliseconds / Computed else 0,
		Totals.MaxMilliseconds,
		Totals.SlowestTile,
		Times.Points,
		Times.Triangulation,
		Times.Sampling,
		Times.Water,
		Times.Appearance,
		Times.Assembly,
		Times.CacheWrite,
		Times.Synchronize,
		Times.Other,
		Totals.YieldMilliseconds,
		Totals.YieldCount,
		table.concat(Waits, "\n")
	)
end

function ComputeProfiler.FormatCompact(Totals)
	local T, Waits = Totals.Milliseconds, {}
	for _, Name in ComputeProfiler.Phases do
		if Totals.WaitCounts[Name] > 0 then
			table.insert(Waits, string.format("%s %.0f/%d", Name, Totals.WaitMilliseconds[Name], Totals.WaitCounts[Name]))
		end
	end
	local Lines = {}
	for Index = 1, #Waits, 3 do table.insert(Lines, table.concat(Waits, " | ", Index, math.min(Index + 2, #Waits))) end
	return string.format("[Compute ms] total %.1f | cache %d | waits %.1f/%d"
		.. "\nTri %.1f | water %.1f | appearance %.1f | points/sample %.1f/%.1f"
		.. "\nMisc %.1f | max %.1f (%s) | phases exclude waits, not CPU"
		.. "\nWait ms/count: %s", Totals.TotalMilliseconds, Totals.CacheHits,
		Totals.YieldMilliseconds, Totals.YieldCount, T.Triangulation, T.Water, T.Appearance,
		T.Points, T.Sampling, T.Assembly + T.CacheWrite + T.Synchronize + T.Other,
		Totals.MaxMilliseconds, Totals.SlowestTile, if #Lines > 0 then table.concat(Lines, "\n") else "none")
end

return table.freeze(ComputeProfiler)
