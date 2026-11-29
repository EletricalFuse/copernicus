--!strict

local BuildProfiler = {}
BuildProfiler.__index = BuildProfiler

BuildProfiler.Phases = table.freeze({
	"Grouping", "Setup", "Vertices", "Faces", "Compact", "Bake", "MeshPart", "Finalize", "Cleanup", "Publish", "Other",
})

local function NewTimings()
	local Timings = {}
	for _, Name in BuildProfiler.Phases do
		Timings[Name] = 0
	end
	return Timings
end

function BuildProfiler.New(Started)
	return setmetatable({
		Started           = Started,
		PhaseStarted      = Started,
		Phase             = "Other",
		Milliseconds      = NewTimings(),
		YieldMilliseconds = 0,
		YieldCount        = 0,
		Finished          = false,
	}, BuildProfiler)
end

function BuildProfiler:SetPhase(Name)
	assert(not self.Finished and self.Milliseconds[Name] ~= nil, "Invalid build profiling phase")
	local Now = os.clock()
	self.Milliseconds[self.Phase] += (Now - self.PhaseStarted) * 1000
	self.PhaseStarted = Now
	self.Phase = Name
end

function BuildProfiler:RecordYield(Milliseconds)
	assert(not self.Finished, "Build profile has already finished")
	self.Milliseconds[self.Phase] -= Milliseconds
	self.YieldMilliseconds += Milliseconds
	self.YieldCount += 1
end

function BuildProfiler:Finish(Finished)
	assert(not self.Finished, "Build profile has already finished")
	self.Milliseconds[self.Phase] += (Finished - self.PhaseStarted) * 1000
	self.Finished = true
	return {
		TotalMilliseconds = (Finished - self.Started) * 1000,
		Milliseconds      = self.Milliseconds,
		YieldMilliseconds = self.YieldMilliseconds,
		YieldCount        = self.YieldCount,
	}
end

function BuildProfiler.NewTotals()
	return {
		Chunks            = 0,
		TotalMilliseconds = 0,
		Milliseconds      = NewTimings(),
		YieldMilliseconds = 0,
		YieldCount        = 0,
		MaxMilliseconds   = 0,
		SlowestTile       = "",
	}
end

function BuildProfiler.Add(Totals, Sample, TileId)
	Totals.Chunks += 1
	Totals.TotalMilliseconds += Sample.TotalMilliseconds
	Totals.YieldMilliseconds += Sample.YieldMilliseconds
	Totals.YieldCount += Sample.YieldCount
	for _, Name in BuildProfiler.Phases do
		Totals.Milliseconds[Name] += Sample.Milliseconds[Name]
	end
	if Totals.Chunks == 1 or Sample.TotalMilliseconds > Totals.MaxMilliseconds then
		Totals.MaxMilliseconds = Sample.TotalMilliseconds
		Totals.SlowestTile = TileId
	end
end

function BuildProfiler.Publish(Status, Totals)
	Status:SetAttribute("BuildProfileChunks", Totals.Chunks)
	Status:SetAttribute("BuildProfileTotalMilliseconds", Totals.TotalMilliseconds)
	Status:SetAttribute("BuildProfileYieldMilliseconds", Totals.YieldMilliseconds)
	Status:SetAttribute("BuildProfileYieldCount", Totals.YieldCount)
	Status:SetAttribute("BuildProfileMaxMilliseconds", Totals.MaxMilliseconds)
	Status:SetAttribute("BuildProfileSlowestTile", Totals.SlowestTile)
	for _, Name in BuildProfiler.Phases do
		Status:SetAttribute("BuildProfile" .. Name .. "Milliseconds", Totals.Milliseconds[Name])
	end
end

function BuildProfiler.Format(Totals)
	local Times = Totals.Milliseconds
	return string.format(
		"[Earth] Build profile | Chunks: %d | Total: %.1fms\nMean: %.1fms"
			.. "\nSlowest: %.1fms | Chunk: %s"
			.. "\nWall time excluding budget waits (not CPU):"
			.. "\nMaterial grouping: %.1fms"
			.. "\nSetup: %.1fms | Vertices: %.1fms | Faces: %.1fms"
			.. "\nBake: %.1fms | MeshPart/collision: %.1fms | Finalize: %.1fms"
			.. "\nCleanup: %.1fms | Publish: %.1fms | Other: %.1fms | Compact: %.1fms"
			.. "\nBudget yields: %.1fms | Waits: %d",
		Totals.Chunks,
		Totals.TotalMilliseconds,
		if Totals.Chunks > 0 then Totals.TotalMilliseconds / Totals.Chunks else 0,
		Totals.MaxMilliseconds,
		Totals.SlowestTile,
		Times.Grouping,
		Times.Setup,
		Times.Vertices,
		Times.Faces,
		Times.Bake,
		Times.MeshPart,
		Times.Finalize,
		Times.Cleanup,
		Times.Publish,
		Times.Other,
		Times.Compact,
		Totals.YieldMilliseconds,
		Totals.YieldCount
	)
end

function BuildProfiler.FormatCompact(Totals)
	local T = Totals.Milliseconds
	return string.format("[Build ms] total %.1f | waits %.1f/%d | max %.1f (%s)"
		.. "\nGroup %.1f | vertices %.1f | faces %.1f | bake %.1f"
		.. "\nMesh/collision %.1f | misc %.1f | phases exclude waits, not CPU",
		Totals.TotalMilliseconds, Totals.YieldMilliseconds, Totals.YieldCount,
		Totals.MaxMilliseconds, Totals.SlowestTile, T.Grouping, T.Vertices, T.Faces, T.Bake,
		T.MeshPart, T.Setup + T.Finalize + T.Cleanup + T.Publish + T.Other + T.Compact)
end

return table.freeze(BuildProfiler)
