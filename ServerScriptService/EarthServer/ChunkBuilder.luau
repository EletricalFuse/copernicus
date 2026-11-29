--!strict

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("EarthShared")
local Types = require(Shared.Types)
local MaterialGroups = require(Shared.MaterialGroups)
local MeshBuilder = require(script.Parent.MeshBuilder)
local RenderMetrics = require(script.Parent.RenderMetrics)

local StreamRibbons = require(Shared.StreamRibbons)

local ChunkBuilder = {}

function ChunkBuilder.Build(
	Mesh: Types.MeshData,
	Settings: Types.Settings,
	Checkpoint: Types.Checkpoint,
	Profile: Types.BuildProfile?
)
	local Chunk: Instance? = nil
	local Metrics = RenderMetrics.New()
	local Success, Failure = pcall(function()
		if Settings.RenderMode == "Single" then
			local Started = os.clock()
			Chunk = MeshBuilder.Build(Mesh, Settings, Checkpoint, Profile)
			Metrics.ColliderMilliseconds = (os.clock() - Started) * 1000
			Metrics.VisualParts = 1
			Metrics.MeshParts = 1
		else
			assert(Settings.RenderMode == "Grouped", "Unknown terrain renderer")
			local Model = Instance.new("Model")
			Chunk = Model
			Model.Name = "Tile_" .. Mesh.Tile.Column .. "_" .. Mesh.Tile.Row
			if Profile then Profile:SetPhase("Grouping") end
			local Groups = MaterialGroups.Partition(Mesh, Checkpoint)
			Checkpoint()

			local Started = os.clock()
			local Collider = MeshBuilder.Build(Mesh, Settings, Checkpoint, Profile, nil, true)
			Collider.Parent = Model
			Collider.Name = "Collision"
			Collider.Transparency = 1
			Collider.CastShadow = false
			Metrics.ColliderMilliseconds = (os.clock() - Started) * 1000
			Metrics.MeshParts = 1
			for Name, Value in Collider:GetAttributes() do Model:SetAttribute(Name, Value) end

			for _, Group in Groups do
				Started = os.clock()
				local Visual, Timings = MeshBuilder.Build(Group.Mesh, Settings, Checkpoint, Profile, Group.Options)
				if Timings then
					Metrics.VisualRemovedAttributes += Timings.RemovedAttributes
					Metrics.VisualCompactMilliseconds += Timings.CompactMilliseconds
				end
				Visual.Parent = Model
				Metrics.VisualMilliseconds += (os.clock() - Started) * 1000
				Metrics.VisualParts += 1
				Metrics.MeshParts += 1
				Metrics[Group.Options.SurfaceType .. "Parts"] += 1
			end
		end

		if Profile then Profile:SetPhase("Finalize") end
		Metrics.CollisionParts = 1
		Metrics.VisualTriangles = #Mesh.Indices / 3
		Metrics.CollisionTriangles = #Mesh.Indices / 3
		if Mesh.StreamMesh then
			local Started = os.clock()
			for _, Stream in StreamRibbons.Partition(Mesh.StreamMesh, Checkpoint) do
				local Visual, Timings = MeshBuilder.Build(Stream, Settings, Checkpoint, nil, {
					SurfaceType = "Water", Material = "SmoothPlastic",
					Center = {X = Mesh.Tile.Size / 2, Y = (Stream.MinHeight + Stream.MaxHeight) / 2, Z = Mesh.Tile.Size / 2},
				})
				if Timings then
					Metrics.StreamUploadMilliseconds += Timings.UploadMilliseconds
					Metrics.StreamCompactMilliseconds += Timings.CompactMilliseconds
					Metrics.StreamBakeMilliseconds += Timings.BakeMilliseconds
					Metrics.StreamMeshPartMilliseconds += Timings.MeshPartMilliseconds
					Metrics.VisualRemovedAttributes += Timings.RemovedAttributes
					Metrics.VisualCompactMilliseconds += Timings.CompactMilliseconds
				end
				Visual.Name = "Streams"
				Visual:SetAttribute("StreamPrototype", true)
				Visual:SetAttribute("StreamTriangles", Stream.SurfaceTriangleCount)
				Visual.CastShadow = false
				Visual.Parent = Chunk
				Metrics.StreamTriangles += Stream.SurfaceTriangleCount
				Metrics.StreamParts += 1
				Metrics.MeshParts += 1; Metrics.VisualParts += 1; Metrics.WaterParts += 1
				Metrics.VisualTriangles += Stream.SurfaceTriangleCount
			end
			Metrics.StreamBuildMilliseconds = (os.clock() - Started) * 1000
			Metrics.VisualMilliseconds += Metrics.StreamBuildMilliseconds
		end
		local Ready = Chunk :: Instance
		Ready:SetAttribute("RenderMode", Settings.RenderMode)
		Ready:SetAttribute("VisualParts", Metrics.VisualParts)
		Ready:SetAttribute("CollisionParts", Metrics.CollisionParts)
		Ready:SetAttribute("MeshParts", Metrics.MeshParts)
		Checkpoint()
	end)

	if not Success then
		if Profile then Profile:SetPhase("Cleanup") end
		if Chunk then Chunk:Destroy() end
		error(Failure, 0)
	end
	if Profile then Profile:SetPhase("Other") end
	return Chunk :: Instance, Metrics
end

return table.freeze(ChunkBuilder)
