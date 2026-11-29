--!strict

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("EarthShared")
local TerrainMesher = require(Shared.TerrainMesher)
local Budget = require(script.Parent.Budget)
local ComputeProfiler = require(script.Parent.ComputeProfiler)

local FoliageTask = require(script.Parent.FoliageTask)

local Worker = {}

function Worker.Start(Actor: Actor)
	FoliageTask.Preload()
	local Result = Actor:WaitForChild("Result") :: BindableEvent

	Actor:BindToMessageParallel("EarthTerrain.Compute", function(JobId, Data, Settings, Biome)
		local Started = os.clock()
		local Profile = if Settings.ProfileCompute then ComputeProfiler.New(Started) else nil
		local function OnYield(Milliseconds)
			if Profile then Profile:RecordYield(Milliseconds) end
		end

		local Foliage, Sample, ComputeElapsed
		local Success, Output = pcall(function()
			local Step = Budget.New(Settings.ComputeBudgetMilliseconds, function()
				return true
			end, if Profile then OnYield else nil)
			local Mesh = TerrainMesher.Build(Data, Settings, Step, Profile)
			local Finished = os.clock()
			ComputeElapsed = (Finished - Started) * 1000
			Sample = if Profile then Profile:Finish(Finished) else nil
			-- Separate budget observer keeps foliage waits out of terrain profiling.
			Foliage = FoliageTask.Build(Mesh, Settings, Biome, Budget.New(Settings.ComputeBudgetMilliseconds, function() return true end))
			return Mesh
		end)

		task.synchronize()
		Result:Fire(JobId, Success, Output, ComputeElapsed or 0, if Success then Sample else nil, Foliage)
	end)

	Result:Fire("Ready", true)
end

return table.freeze(Worker)
