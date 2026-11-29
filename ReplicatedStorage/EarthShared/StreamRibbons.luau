--!strict
local Appearance = require(script.Parent.SurfaceAppearance)
local Rules = require(script.Parent.AppearanceRules)
local Ribbons = {}

local function Orient(A, B, P)
	return (B.X - A.X) * (P.Z - A.Z) - (B.Z - A.Z) * (P.X - A.X)
end

local function Clip(Polygon, A, B, Outside)
	local Result = {}
	if #Polygon == 0 then return Result end
	local Previous, Before = Polygon[#Polygon], Orient(A, B, Polygon[#Polygon])
	local function Inside(Value) return if Outside then Value <= 0 else Value >= 0 end
	for _, P in Polygon do
		local After = Orient(A, B, P)
		if Inside(Before) ~= Inside(After) then
			local T = Before / (Before - After)
			table.insert(Result, {X = Previous.X + (P.X - Previous.X) * T, Z = Previous.Z + (P.Z - Previous.Z) * T})
		end
		if Inside(After) then table.insert(Result, P) end
		Previous, Before = P, After
	end
	return Result
end

local function Subtract(Polygon, Cutter)
	local Pieces, Remaining = {}, Polygon
	for Index, A in Cutter do
		local B = Cutter[Index % #Cutter + 1]
		local Piece = Clip(Remaining, A, B, true)
		if #Piece >= 3 then table.insert(Pieces, Piece) end
		Remaining = Clip(Remaining, A, B)
		if #Remaining == 0 then break end
	end
	return Pieces
end

local function Mix(A, B, T)
	return Rules.Pack(math.floor(A / 65536) * (1 - T) + math.floor(B / 65536) * T,
		math.floor(A / 256) % 256 * (1 - T) + math.floor(B / 256) % 256 * T,
		A % 256 * (1 - T) + B % 256 * T)
end

function Ribbons.Build(Terrain, Grid, Segments, Checkpoint, TriangleBudget)
	local Mesh = {Tile = Terrain.Tile, Positions = {}, Normals = {}, Colors = {}, Indices = {},
		FaceSurfaces = {}, FaceColors = {}, FaceRgb = {}, SurfaceVertexCount = 0, SurfaceTriangleCount = 0,
		MinHeight = math.huge, MaxHeight = -math.huge, WaterTriangleCount = 0}
	local Buckets, Cell, Width = {}, 120, math.ceil(Terrain.Tile.Size / 120)
	local Covered = {}
	for Face = 1, Terrain.SurfaceTriangleCount do
		if Terrain.FaceSurfaces[Face] ~= "Water" then
			local Offset = (Face - 1) * 3
			local A, B, C = Terrain.Positions[Terrain.Indices[Offset + 1]], Terrain.Positions[Terrain.Indices[Offset + 2]], Terrain.Positions[Terrain.Indices[Offset + 3]]
			for Row = math.max(0, math.floor(math.min(A.Z, B.Z, C.Z) / Cell)), math.min(Width - 1, math.floor(math.max(A.Z, B.Z, C.Z) / Cell)) do
				for Column = math.max(0, math.floor(math.min(A.X, B.X, C.X) / Cell)), math.min(Width - 1, math.floor(math.max(A.X, B.X, C.X) / Cell)) do
					local Key = Row * Width + Column + 1
					Buckets[Key] = Buckets[Key] or {}; table.insert(Buckets[Key], Face)
				end
			end
		end
		if Face % 64 == 0 then Checkpoint() end
	end
	for _, S in Segments do
		local AX, AZ, BX, BZ = S[1] - Terrain.Tile.MinX, S[2] - Terrain.Tile.MinZ, S[3] - Terrain.Tile.MinX, S[4] - Terrain.Tile.MinZ
		local DX, DZ = BX - AX, BZ - AZ
		local Length = math.sqrt(DX * DX + DZ * DZ)
		if Length < 0.0001 then continue end
		local WA, WB = S[8] or S[5], S[9] or S[5]
		local NX, NZ = -DZ / Length * WA / 2, DX / Length * WA / 2
		local MX, MZ = -DZ / Length * WB / 2, DX / Length * WB / 2
		-- Shared endpoint caps overlap slightly so bends do not leave gaps.
		local EX, EZ = DX / Length * WA / 2, DZ / Length * WA / 2
		local FX, FZ = DX / Length * WB / 2, DZ / Length * WB / 2
		local Polygon = {{X = AX - EX + NX, Z = AZ - EZ + NZ}, {X = AX - EX - NX, Z = AZ - EZ - NZ},
			{X = BX + FX - MX, Z = BZ + FZ - MZ}, {X = BX + FX + MX, Z = BZ + FZ + MZ}}
		local Radius, Seen = S[5], {}
		for Row = math.max(0, math.floor((math.min(AZ, BZ) - Radius) / Cell)), math.min(Width - 1, math.floor((math.max(AZ, BZ) + Radius) / Cell)) do
			for Column = math.max(0, math.floor((math.min(AX, BX) - Radius) / Cell)), math.min(Width - 1, math.floor((math.max(AX, BX) + Radius) / Cell)) do
				for _, Face in Buckets[Row * Width + Column + 1] or {} do Seen[Face] = true end
			end
		end
		local Faces = {}; for Face in Seen do table.insert(Faces, Face) end; table.sort(Faces)
		for _, Face in Faces do
			local Offset = (Face - 1) * 3
			local A, B, C = Terrain.Positions[Terrain.Indices[Offset + 1]], Terrain.Positions[Terrain.Indices[Offset + 2]], Terrain.Positions[Terrain.Indices[Offset + 3]]
			if Orient(A, B, C) < 0 then B, C = C, B end
			local Area = Orient(A, B, C)
			if Area < 0.000001 then continue end
			local Piece = Clip(Clip(Clip(Polygon, A, B), B, C), C, A)
			local Pieces = {Piece}
			for _, Previous in Covered[Face] or {} do
				local Remaining = {}
				for _, Current in Pieces do for _, Part in Subtract(Current, Previous) do table.insert(Remaining, Part) end end
				Pieces = Remaining
			end
			Covered[Face] = Covered[Face] or {}; table.insert(Covered[Face], Polygon)
			for _, Piece in Pieces do
			for Corner = 2, #Piece - 1 do
				local P, Q, R = Piece[1], Piece[Corner], Piece[Corner + 1]
				if Orient(P, Q, R) <= 0.000001 then continue end
				local X, Z = (P.X + Q.X + R.X) / 3, (P.Z + Q.Z + R.Z) / 3
				local Class, Color, Coverage = Appearance.Sample(Grid, Terrain.Tile.MinX + X, Terrain.Tile.MinZ + Z, true)
				local T = math.clamp(((X - AX) * DX + (Z - AZ) * DZ) / (Length * Length), 0, 1)
				local Fallback = Mix(S[6], S[7], T)
				Color = if Color == -1 then Fallback else Mix(Fallback, Color,
					0.85 * (Coverage or 1) * (if Class == 80 then 1 else 0.5))
				for _, Position in {P, R, Q} do
					local Y = (Orient(B, C, Position) * A.Y + Orient(C, A, Position) * B.Y + Orient(A, B, Position) * C.Y) / Area + 0.15
					table.insert(Mesh.Positions, {X = Position.X, Y = Y, Z = Position.Z})
					table.insert(Mesh.Normals, {X = 0, Y = 1, Z = 0}); table.insert(Mesh.Colors, 4)
					table.insert(Mesh.Indices, #Mesh.Positions)
					Mesh.MinHeight, Mesh.MaxHeight = math.min(Mesh.MinHeight, Y), math.max(Mesh.MaxHeight, Y)
				end
				table.insert(Mesh.FaceSurfaces, "Water"); table.insert(Mesh.FaceColors, 4); table.insert(Mesh.FaceRgb, Color)
				assert(#Mesh.FaceRgb <= (TriangleBudget or 4096), "Stream ribbon triangle budget exceeded")
			end
			end
			Checkpoint()
		end
	end
	Mesh.SurfaceVertexCount, Mesh.SurfaceTriangleCount = #Mesh.Positions, #Mesh.FaceRgb
	Mesh.WaterTriangleCount = Mesh.SurfaceTriangleCount
	return if Mesh.SurfaceTriangleCount > 0 then Mesh else nil
end

-- Preserve every face while keeping each editable mesh within engine limits.
function Ribbons.Partition(Mesh, Checkpoint, FaceLimit)
 local Limit = FaceLimit or 16384
 assert(Limit >= 1 and Limit <= 20000 and Limit % 1 == 0, "Invalid stream mesh partition limit")
 if Mesh.SurfaceTriangleCount <= Limit then return {Mesh} end
 local Parts = {}
 for First = 1, Mesh.SurfaceTriangleCount, Limit do
  local Part = {Tile = Mesh.Tile, Positions = {}, Normals = {}, Colors = {}, Indices = {},
   FaceSurfaces = {}, FaceColors = {}, FaceRgb = {}, MinHeight = math.huge, MaxHeight = -math.huge}
  for Face = First, math.min(First + Limit - 1, Mesh.SurfaceTriangleCount) do
   for Corner = 1, 3 do
    local Index = Mesh.Indices[(Face - 1) * 3 + Corner]
    local P = Mesh.Positions[Index]
    table.insert(Part.Positions, P); table.insert(Part.Normals, Mesh.Normals[Index])
    table.insert(Part.Colors, Mesh.Colors[Index]); table.insert(Part.Indices, #Part.Positions)
    Part.MinHeight, Part.MaxHeight = math.min(Part.MinHeight, P.Y), math.max(Part.MaxHeight, P.Y)
   end
   table.insert(Part.FaceSurfaces, Mesh.FaceSurfaces[Face]); table.insert(Part.FaceColors, Mesh.FaceColors[Face])
   table.insert(Part.FaceRgb, Mesh.FaceRgb[Face])
   if Face % 64 == 0 then Checkpoint() end
  end
  Part.SurfaceVertexCount = #Part.Positions
  Part.SurfaceTriangleCount = #Part.FaceRgb; Part.WaterTriangleCount = Part.SurfaceTriangleCount
  table.insert(Parts, Part); Checkpoint()
 end
 return Parts
end

return table.freeze(Ribbons)
