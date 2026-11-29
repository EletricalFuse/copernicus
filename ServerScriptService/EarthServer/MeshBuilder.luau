--!strict

local AssetService = game:GetService("AssetService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("EarthShared")
local Types = require(Shared.Types)
local Geo = require(Shared.Geo)
local SurfaceRules = require(Shared.SurfaceRules)

local MeshBuilder = {}

function MeshBuilder.Build(
	Mesh: Types.MeshData,
	Settings: Types.Settings,
	Checkpoint: Types.Checkpoint,
	Profile: Types.BuildProfile?,
	Visual: Types.VisualOptions?,
	CollisionOnly: boolean?
)
	assert((Mesh.MaxHeight - Mesh.MinHeight) * Settings.StudsPerMeter
		* Settings.ElevationExaggeration <= 2048, "Scaled chunk height exceeds 2048 studs")

	assert(not CollisionOnly or Visual == nil, "Collision-only meshes cannot be visual groups")
	local WeldWater = Visual ~= nil and Visual.SurfaceType == "Water"
	local Editable: EditableMesh? = nil
	local Part: MeshPart? = nil
	local Timings = {UploadMilliseconds = 0, CompactMilliseconds = 0, BakeMilliseconds = 0,
		MeshPartMilliseconds = 0, RemovedAttributes = 0}

	local Success, Failure = pcall(function()
		Checkpoint()
		if Profile then Profile:SetPhase("Setup") end

		Editable = AssetService:CreateEditableMesh()
		assert(Editable, "EditableMesh allocation failed; check mesh API permissions and memory")

		local Active = Editable :: EditableMesh
		local UploadStarted = os.clock()
		local HalfSize = Mesh.Tile.Size / 2
		local CenterHeight = (Mesh.MinHeight + Mesh.MaxHeight) / 2
		local LocalCenter = if Visual then Visual.Center else {X = HalfSize, Y = CenterHeight, Z = HalfSize}
		local VertexIds, NormalIds, ColorIds = {}, {}, {}
		local RgbIds = {}
		local Welded = {}

		for _, Color in if CollisionOnly then {} else SurfaceRules.Palette do
			table.insert(ColorIds, Active:AddColor(Color3.new(Color[1], Color[2], Color[3]), 1))
		end

		if Profile then Profile:SetPhase("Vertices") end
		for Index, Position in Mesh.Positions do
			local VertexId
			local ByY, ByZ
			if WeldWater then
				ByY = Welded[Position.X]
				if not ByY then ByY = {}; Welded[Position.X] = ByY end
				ByZ = ByY[Position.Y]
				if not ByZ then ByZ = {}; ByY[Position.Y] = ByZ end
				VertexId = ByZ[Position.Z]
			end
			if not VertexId then
				VertexId = Active:AddVertex(Vector3.new(
					(Position.X - LocalCenter.X) * Settings.StudsPerMeter,
					(Position.Y - LocalCenter.Y) * Settings.StudsPerMeter * Settings.ElevationExaggeration,
					(Position.Z - LocalCenter.Z) * Settings.StudsPerMeter
				))
				if ByZ then ByZ[Position.Z] = VertexId end
			end
			VertexIds[Index] = VertexId

			if not CollisionOnly and not WeldWater and not Settings.FlatShading then
				local Normal = Mesh.Normals[Index]

				NormalIds[Index] = Active:AddNormal(Vector3.new(
					Normal.X,
					Normal.Y / Settings.ElevationExaggeration,
					Normal.Z
				).Unit)
			end

			if Index % 32 == 0 then
				Checkpoint()
			end
		end

		if Profile then Profile:SetPhase("Faces") end
		for Offset = 1, #Mesh.Indices, 3 do
			local First, Second, Third = Mesh.Indices[Offset], Mesh.Indices[Offset + 1], Mesh.Indices[Offset + 2]
			local Face = Active:AddTriangle(VertexIds[First], VertexIds[Second], VertexIds[Third])
			if not CollisionOnly then
				local FaceColor = if Mesh.FaceColors then Mesh.FaceColors[(Offset + 2) / 3] else nil
				if FaceColor == 0 then FaceColor = nil end
				local IsWater = if Mesh.FaceSurfaces then Mesh.FaceSurfaces[(Offset + 2) / 3] == "Water" else FaceColor == 4

				if Settings.FlatShading or IsWater then
					local NormalId = Active:AddNormal()
					Active:SetFaceNormals(Face, {NormalId, NormalId, NormalId})
				else
					Active:SetFaceNormals(Face, {NormalIds[First], NormalIds[Second], NormalIds[Third]})
				end

				local Rgb = if Mesh.FaceRgb then Mesh.FaceRgb[(Offset + 2) / 3] else nil
				if Rgb ~= nil then
					local ColorId = RgbIds[Rgb]
					if not ColorId then
						ColorId = Active:AddColor(Color3.fromRGB(math.floor(Rgb / 65536), math.floor(Rgb / 256) % 256, Rgb % 256), 1)
						RgbIds[Rgb] = ColorId
					end
					Active:SetFaceColors(Face, {ColorId, ColorId, ColorId})
				else
					Active:SetFaceColors(Face, {
						ColorIds[FaceColor or Mesh.Colors[First]],
						ColorIds[FaceColor or Mesh.Colors[Second]],
						ColorIds[FaceColor or Mesh.Colors[Third]],
					})
				end
			end

			if Offset % 96 == 1 then
				Checkpoint()
			end
		end

		Timings.UploadMilliseconds = (os.clock() - UploadStarted) * 1000
		Checkpoint()
		-- Cleanup is disabled for the comparison. Retain its checkpoint and
		-- timing fields so only attribute removal changes between benchmarks.
		if Visual then
			if Profile then Profile:SetPhase("Compact") end
			Checkpoint()
		end

		if Profile then Profile:SetPhase("Bake") end
		local EngineStarted = os.clock()
		local Result, Content = AssetService:CreateDataModelContentAsync(Content.fromObject(Active))
		Timings.BakeMilliseconds = (os.clock() - EngineStarted) * 1000
		assert(Result == Enum.CreateContentResult.Success, "Static mesh baking failed: " .. tostring(Result))

		Checkpoint()

		if Profile then Profile:SetPhase("MeshPart") end
		EngineStarted = os.clock()
		Part = AssetService:CreateMeshPartAsync(Content, {
			CollisionFidelity = if Visual then Enum.CollisionFidelity.Box else Enum.CollisionFidelity[Settings.CollisionFidelity],
			RenderFidelity    = Enum.RenderFidelity.Precise,
		})
		Timings.MeshPartMilliseconds = (os.clock() - EngineStarted) * 1000

		Checkpoint()

		if Profile then Profile:SetPhase("Finalize") end
		local Ready = Part :: MeshPart
		local Center = Geo.ToStuds({
			X = Mesh.Tile.MinX + LocalCenter.X,
			Y = LocalCenter.Y,
			Z = Mesh.Tile.MinZ + LocalCenter.Z,
		}, Settings)

		Ready.Name = if Visual then Visual.SurfaceType else "Tile_" .. Mesh.Tile.Column .. "_" .. Mesh.Tile.Row
		local Size = Active:GetSize()
		Ready.Size = if Visual then Vector3.new(math.max(Size.X, 0.001), math.max(Size.Y, 0.001), math.max(Size.Z, 0.001)) else Size
		Ready.CFrame = CFrame.new(Center.X, Center.Y, Center.Z)
		Ready.Anchored = true
		if CollisionOnly then Ready.Transparency = 1; Ready.CastShadow = false end
		Ready.CanCollide = Visual == nil
		Ready.CanTouch = false
		Ready.CanQuery = Visual == nil
		Ready.Material = if Visual then Enum.Material[Visual.Material] else Enum.Material.SmoothPlastic
		Ready.Color = Color3.new(1, 1, 1)

		Ready:SetAttribute("TileId", Mesh.Tile.Id)
		Ready:SetAttribute("SurfaceTriangles", Mesh.SurfaceTriangleCount)
		Ready:SetAttribute("WaterTriangles", Mesh.WaterTriangleCount or 0)
		Ready:SetAttribute("TotalTriangles", #Mesh.Indices / 3)
		Ready:SetAttribute("SampleSpacingMeters", Settings.SampleSpacingMeters)
		Ready:SetAttribute("FlatShading", Settings.FlatShading)
		Ready:SetAttribute("Mesher", Settings.Mesher)
		Ready:SetAttribute("TerrainSeed", Settings.TerrainSeed)
		Ready:SetAttribute("ElevationExaggeration", Settings.ElevationExaggeration)
		if Visual then Ready:SetAttribute("SurfaceType", Visual.SurfaceType) end
	end)

	if Profile then Profile:SetPhase("Cleanup") end
	if Editable then
		Editable:Destroy()
	end

	if not Success then
		if Part then
			Part:Destroy()
		end

		error(Failure, 0)
	end

	if Profile then Profile:SetPhase("Other") end
	return Part :: MeshPart, Timings
end

return table.freeze(MeshBuilder)
