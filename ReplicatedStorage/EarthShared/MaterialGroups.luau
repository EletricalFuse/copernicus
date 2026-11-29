--!strict

local Types = require(script.Parent.Types)
local MaterialRules = require(script.Parent.MaterialRules)

local MaterialGroups = {}

function MaterialGroups.Partition(Mesh: Types.MeshData, Checkpoint: Types.Checkpoint)
	local Surfaces = Mesh.FaceSurfaces
	assert(Surfaces and #Surfaces == #Mesh.Indices / 3, "Material grouping requires one surface tag per triangle")
	local Groups = {}

	for Offset = 1, #Mesh.Indices, 3 do
		local Face = (Offset + 2) / 3
		local SurfaceType = Surfaces[Face]
		assert(MaterialRules.Materials[SurfaceType], "Unknown surface type: " .. tostring(SurfaceType))
		local Group = Groups[SurfaceType]
		if not Group then
			Group = {
				SurfaceType = SurfaceType,
				Vertices    = {},
				Minimum     = {X = math.huge, Y = math.huge, Z = math.huge},
				Maximum     = {X = -math.huge, Y = -math.huge, Z = -math.huge},
				Mesh        = {
					Tile                 = Mesh.Tile,
					Positions            = {},
					Normals              = {},
					Colors               = {},
					Indices              = {},
					FaceColors           = {},
					FaceSurfaces         = {},
					FaceRgb              = if Mesh.FaceRgb then {} else nil,
					FaceLandCover        = if Mesh.FaceLandCover then {} else nil,
					SurfaceVertexCount   = 0,
					SurfaceTriangleCount = 0,
					WaterTriangleCount   = 0,
					MinHeight            = math.huge,
					MaxHeight            = -math.huge,
				},
			}
			Groups[SurfaceType] = Group
		end

		local Output = Group.Mesh
		for Corner = Offset, Offset + 2 do
			local Original = Mesh.Indices[Corner]
			local Mapped = Group.Vertices[Original]
			if not Mapped then
				local Position = Mesh.Positions[Original]
				table.insert(Output.Positions, Position)
				table.insert(Output.Normals, Mesh.Normals[Original])
				table.insert(Output.Colors, Mesh.Colors[Original])
				Mapped = #Output.Positions
				Group.Vertices[Original] = Mapped
				if Original <= Mesh.SurfaceVertexCount then Output.SurfaceVertexCount += 1 end
				for _, Axis in {"X", "Y", "Z"} do
					Group.Minimum[Axis] = math.min(Group.Minimum[Axis], Position[Axis])
					Group.Maximum[Axis] = math.max(Group.Maximum[Axis], Position[Axis])
				end
			end
			table.insert(Output.Indices, Mapped)
		end
		table.insert(Output.FaceColors, if Mesh.FaceColors then Mesh.FaceColors[Face] or 0 else 0)
		table.insert(Output.FaceSurfaces, SurfaceType)
		if Mesh.FaceRgb then table.insert(Output.FaceRgb, Mesh.FaceRgb[Face]) end
		if Mesh.FaceLandCover then table.insert(Output.FaceLandCover, Mesh.FaceLandCover[Face]) end
		if Face <= Mesh.SurfaceTriangleCount then Output.SurfaceTriangleCount += 1 end
		if SurfaceType == "Water" then Output.WaterTriangleCount += 1 end
		if Face % 32 == 0 then Checkpoint() end
	end

	local Result = {}
	local Emitted = 0
	for _, SurfaceType in MaterialRules.Order do
		local Group = Groups[SurfaceType]
		if Group then
			assert(not Group.Emitted, "Duplicate surface in MaterialRules.Order: " .. SurfaceType)
			Group.Emitted = true
			Emitted += #Group.Mesh.Indices
			Group.Mesh.MinHeight = Group.Minimum.Y
			Group.Mesh.MaxHeight = Group.Maximum.Y
			table.insert(Result, {
				Mesh    = Group.Mesh,
				Options = {
					SurfaceType = SurfaceType,
					Material    = MaterialRules.Materials[SurfaceType],
					Center      = {
						X = (Group.Minimum.X + Group.Maximum.X) / 2,
						Y = (Group.Minimum.Y + Group.Maximum.Y) / 2,
						Z = (Group.Minimum.Z + Group.Maximum.Z) / 2,
					},
				},
			})
		end
	end
	assert(Emitted == #Mesh.Indices, "MaterialRules.Order is missing a used surface type")
	return Result
end

return table.freeze(MaterialGroups)
