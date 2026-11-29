--!strict
local Placement = {Version = "foliage-v1", CellMeters = 120, MaxPerTile = 256}

-- Stateless integer hash: placement does not depend on traversal or load order.
function Placement.Random(Column: number, Row: number, Seed: number, Channel: number): number
	local Value = bit32.bxor(bit32.band(Column, 0xffffffff), bit32.lrotate(bit32.band(Row, 0xffffffff), 16), bit32.band(Seed, 0xffffffff), Channel * 7919)
	Value = bit32.bxor(Value, bit32.lshift(Value, 13))
	Value = bit32.bxor(Value, bit32.rshift(Value, 17))
	Value = bit32.bxor(Value, bit32.lshift(Value, 5))
	Value = bit32.band(Value + bit32.lshift(Value, 10), 0xffffffff)
	Value = bit32.bxor(Value, bit32.rshift(Value, 6))
	Value = bit32.band(Value + bit32.lshift(Value, 3), 0xffffffff)
	Value = bit32.bxor(Value, bit32.rshift(Value, 11))
	Value = bit32.band(Value + bit32.lshift(Value, 15), 0xffffffff)
	return Value / 4294967296
end

function Placement.Species(Class: number, Surface: string, Elevation: number, Slope: number, Biome, Choice: number): string?
	if Surface == "Water" or Surface == "Snow" or Slope > 0.65 then return nil end
	if Class == 10 and Elevation <= Biome.MaxTreeElevation and Choice < 0.65 then return Biome.Tree end
	if Class == 20 and Choice < 0.2 then
		return if Biome.Cactus and Elevation < 1500 then "Cactus" else "Shrub"
	end
	if Class == 30 and Choice < 0.06 then return "Shrub" end
	return nil
end

function Placement.Plan(Mesh, Settings, Biome, Checkpoint)
	local Result = {}
	if not Mesh.FaceLandCover then return Result end
	local Tile, Cell = Mesh.Tile, Placement.CellMeters
	for Row = math.floor(Tile.MinZ / Cell), math.ceil((Tile.MinZ + Tile.Size) / Cell) - 1 do
		for Column = math.floor(Tile.MinX / Cell), math.ceil((Tile.MinX + Tile.Size) / Cell) - 1 do
			local X = (Column + 0.2 + 0.6 * Placement.Random(Column, Row, Settings.TerrainSeed, 1)) * Cell
			local Z = (Row + 0.2 + 0.6 * Placement.Random(Column, Row, Settings.TerrainSeed, 2)) * Cell
			if X >= Tile.MinX and X < Tile.MinX + Tile.Size and Z >= Tile.MinZ and Z < Tile.MinZ + Tile.Size then
				local LocalX, LocalZ = X - Tile.MinX, Z - Tile.MinZ
				for Face = 1, Mesh.SurfaceTriangleCount do
					local Offset = (Face - 1) * 3
					local A, B, C = Mesh.Positions[Mesh.Indices[Offset + 1]], Mesh.Positions[Mesh.Indices[Offset + 2]], Mesh.Positions[Mesh.Indices[Offset + 3]]
					local Denominator = (B.Z - C.Z) * (A.X - C.X) + (C.X - B.X) * (A.Z - C.Z)
					if math.abs(Denominator) > 0.00001 then
						local U = ((B.Z - C.Z) * (LocalX - C.X) + (C.X - B.X) * (LocalZ - C.Z)) / Denominator
						local V = ((C.Z - A.Z) * (LocalX - C.X) + (A.X - C.X) * (LocalZ - C.Z)) / Denominator
						if U >= 0 and V >= 0 and U + V <= 1 then
							local Y = U * A.Y + V * B.Y + (1 - U - V) * C.Y
							local NX = (B.Y - A.Y) * (C.Z - A.Z) - (B.Z - A.Z) * (C.Y - A.Y)
							local NY = (B.Z - A.Z) * (C.X - A.X) - (B.X - A.X) * (C.Z - A.Z)
							local NZ = (B.X - A.X) * (C.Y - A.Y) - (B.Y - A.Y) * (C.X - A.X)
							local Slope = math.sqrt(NX * NX + NZ * NZ) * Settings.ElevationExaggeration / math.max(math.abs(NY), 0.00001)
							local Species = Placement.Species(Mesh.FaceLandCover[Face], Mesh.FaceSurfaces[Face], Y, Slope, Biome,
								Placement.Random(Column, Row, Settings.TerrainSeed, 3))
							if Species and #Result < Placement.MaxPerTile then
								table.insert(Result, {Species, X, Y, Z, Placement.Random(Column, Row, Settings.TerrainSeed, 4) * math.pi * 2,
									0.8 + Placement.Random(Column, Row, Settings.TerrainSeed, 5) * 0.4})
							end
							break
						end
					end
					if Face % 128 == 0 then Checkpoint() end
				end
			end
			Checkpoint()
		end
	end
	return Result
end
return table.freeze(Placement)
