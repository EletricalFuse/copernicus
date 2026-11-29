--!strict

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("EarthShared")
local Types = require(Shared.Types)
local TerrainMesher = require(Shared.TerrainMesher)
local TileMath = require(Shared.TileMath)
local ComputeProfiler = require(script.Parent.ComputeProfiler)

local FoliageTask = require(script.Parent.FoliageTask)

local Executor = {}
Executor.__index = Executor

function Executor.New(
	Settings: Types.Settings,
	Bootstrap: Script,
	Owner: Instance,
	IsCurrent: () -> boolean,
	Cache,
	Biome
)
	local self = setmetatable({
		Settings    = Settings,
		Workers     = {} :: {any},
		Destroyed   = false,
		Concurrency = if Settings.Executor == "Actors" then Settings.WorkerCount else 1,
		NextJob     = 0,
		Folder      = nil :: Folder?,
		Cache       = Cache,
		Biome       = Biome,
	}, Executor)

	if Settings.Executor == "Serial" then
		return self
	end

	local Folder = Instance.new("Folder")
	Folder.Name = "Workers"
	Folder.Parent = Owner
	self.Folder = Folder

	local Success, Failure = pcall(function()
		for WorkerIndex = 1, Settings.WorkerCount do
			local Actor = Instance.new("Actor")
			Actor.Name = "EarthWorker" .. WorkerIndex

			local Result = Instance.new("BindableEvent")
			Result.Name = "Result"
			Result.Parent = Actor

			local Worker: any = {
				Actor   = Actor,
				Ready   = false,
				Pending = nil,
			}

			Worker.Connection = Result.Event:Connect(function(JobId, Ok, Output, Elapsed, Sample, Foliage)
				if JobId == "Ready" then
					Worker.Ready = true
					return
				end

				local Pending = Worker.Pending

				if Pending and Pending.Id == JobId then
					Pending.Success, Pending.Output, Pending.Elapsed = Ok, Output, Elapsed
					Pending.Sample = Sample
				Pending.Foliage = Foliage
					Pending.Done = true
				end
			end)

			table.insert(self.Workers, Worker)

			local Runner = Bootstrap:Clone()
			Runner.Enabled = false
			Runner.Name = "Bootstrap"
			Runner:SetAttribute("EarthWorker", true)
			Runner.Parent = Actor
			Actor.Parent = Folder
			Runner.Enabled = true
		end

		local Started = os.clock()

		for _, Worker in self.Workers do
			while not Worker.Ready do
				assert(IsCurrent(), "Earth generation cancelled")
				assert(os.clock() - Started < Settings.WorkerTimeoutSeconds, "Actor startup timed out")

				task.wait()
			end
		end
	end)

	if not Success then
		self:Destroy()
		error(Failure, 0)
	end

	return self
end

function Executor:Compute(Data: Types.TileData, Checkpoint: Types.Checkpoint): (Types.MeshData, number, any?, any?)
	local Key = TileMath.CacheKey(Data.Grid.Id, Data.Tile, self.Settings)
	local Cached = self.Cache:Get(Key)

	if Cached then
		Checkpoint()
		local Foliage = FoliageTask.Build(Cached, self.Settings, self.Biome, Checkpoint)
		return Cached, 0, if self.Settings.ProfileCompute then ComputeProfiler.CacheHit() else nil, Foliage
	end

	if self.Settings.Executor == "Serial" then
		local Started = os.clock()
		local Profile = if self.Settings.ProfileCompute then ComputeProfiler.New(Started) else nil
		local function OnYield(Milliseconds)
			if Profile then Profile:RecordYield(Milliseconds) end
		end
		local function Step(ForceYield)
			Checkpoint(ForceYield, if Profile then OnYield else nil, self.Settings.ComputeBudgetMilliseconds)
		end
		local Mesh = TerrainMesher.Build(Data, self.Settings, Step, Profile)

		if Profile then Profile:SetPhase("CacheWrite") end
		self.Cache:Set(Key, Mesh)

		local Finished = os.clock()
		local Sample = if Profile then Profile:Finish(Finished) else nil
		local Foliage = FoliageTask.Build(Mesh, self.Settings, self.Biome, function(ForceYield) Checkpoint(ForceYield, nil, self.Settings.ComputeBudgetMilliseconds) end)
		return Mesh, (Finished - Started) * 1000, Sample, Foliage
	end

	assert(not self.Destroyed, "Executor has been destroyed")

	local Available: any = nil

	for _, Worker in self.Workers do
		if not Worker.Pending then
			Available = Worker
			break
		end
	end

	assert(Available, "Actor executor capacity exceeded")

	self.NextJob += 1

	local Pending: any = {
		Id   = self.NextJob,
		Done = false,
	}

	Available.Pending = Pending

	local Started = os.clock()
	Available.Actor:SendMessage("EarthTerrain.Compute", Pending.Id, Data, self.Settings, self.Biome)

	local Success, Failure = pcall(function()
		while not Pending.Done do
			Checkpoint(true)

			assert(not self.Destroyed, "Executor destroyed while computing")
			assert(os.clock() - Started < self.Settings.WorkerTimeoutSeconds, "Actor computation timed out")
		end
	end)

	Available.Pending = nil

	if not Success then
		error(Failure, 0)
	end

	assert(Pending.Success, tostring(Pending.Output))

	Checkpoint()
	self.Cache:Set(Key, Pending.Output)

	return Pending.Output, Pending.Elapsed, Pending.Sample, Pending.Foliage
end

function Executor:Destroy()
	if self.Destroyed then
		return
	end

	self.Destroyed = true

	for _, Worker in self.Workers do
		Worker.Connection:Disconnect()
		Worker.Pending = nil
	end

	table.clear(self.Workers)

	if self.Folder then
		self.Folder:Destroy()
		self.Folder = nil
	end
end

return Executor
