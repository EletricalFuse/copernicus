--!strict

local Budget = require(script.Parent.Budget)
local BuildProfiler = require(script.Parent.BuildProfiler)

local ChunkScheduler = {}

function ChunkScheduler.Run(
	Tiles,
	Provider,
	Executor,
	Builder,
	Settings,
	Staging,
	IsCurrent,
	Report
)
	local NextTile, Finished = 1, 0
	local TotalTriangles = 0
	local Building = false
	local Failure: string? = nil
	local Concurrency = math.min(Executor.Concurrency, #Tiles)

	local function Active()
		return IsCurrent() and Failure == nil
	end

	for _ = 1, Concurrency do
		task.spawn(function()
			local CurrentProfile = nil
			local function OnYield(Milliseconds)
				if CurrentProfile then
					CurrentProfile:RecordYield(Milliseconds)
				end
			end
			local Checkpoint = Budget.New(Settings.BudgetMilliseconds, Active,
				if Settings.ProfileBuild then OnYield else nil)

			local Success, Message = pcall(function()
				while Active() do
					local Tile = Tiles[NextTile]

					if not Tile then
						break
					end

					NextTile += 1
					Report("Fetching", Tile.Id)
					local Data = Provider:GetTile(Tile, Checkpoint)
					Checkpoint()
					Report("Computing", Tile.Id)

					local Mesh, ComputeMilliseconds, ComputeSample, Foliage = Executor:Compute(Data, Checkpoint)
					if Settings.MaxTriangles then
						local TriangleCopies = if Settings.RenderMode == "Grouped" then 2 else 1
						TotalTriangles += #Mesh.Indices / 3 * TriangleCopies
						TotalTriangles += if Mesh.StreamMesh then Mesh.StreamMesh.SurfaceTriangleCount else 0
						assert(TotalTriangles <= Settings.MaxTriangles, "Refined region including render copies exceeds MaxTriangles")
					end
					Checkpoint()

					while Building do
						Checkpoint(true)
					end

					Building = true
					Report("Building", Tile.Id)

					local Started = os.clock()
					local Profile = if Settings.ProfileBuild then BuildProfiler.New(Started) else nil
					CurrentProfile = Profile
					local Built, Part, RenderSample = pcall(Builder.Build, Mesh, Settings, Checkpoint, Profile)
					CurrentProfile = nil

					Building = false

					if not Built then
						error(Part, 0)
					end

					if not Active() then
						Part:Destroy()
						return
					end

					if Profile then Profile:SetPhase("Publish") end
					Part.Parent = Staging
					local FinishedAt = os.clock()
					local Sample = if Profile then Profile:Finish(FinishedAt) else nil

					Report(
						"ChunkReady",
						Tile.Id,
						Mesh,
						ComputeMilliseconds,
						(FinishedAt - Started) * 1000,
						Sample,
						ComputeSample,
						RenderSample,
						Foliage
					)
				end
			end)

			if not Success and Active() then
				Failure = tostring(Message)
			end

			Finished += 1
		end)
	end

	while Finished < Concurrency and IsCurrent() do
		task.wait()
	end

	assert(IsCurrent(), "Earth generation cancelled")

	if Failure then
		error(Failure, 0)
	end
end

return table.freeze(ChunkScheduler)
