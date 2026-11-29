--!strict
local Placement = {Version = "foliage-v1", DensityVersion = "forest-region-v1",
	CellMeters = 120, MaxPerTile = 2048, MinSpacingMeters = 25, DenseSpacingMeters = 15}

local StreamModule
local ForestModule, ForestLayer
-- Workers call this while synchronized; require is forbidden in parallel phases.
function Placement.Preload()
 StreamModule = StreamModule or require(script.Parent.StreamData)
 ForestModule = ForestModule or require(script.Parent.ForestPatch)
 ForestLayer = ForestLayer or require(script.Parent.ForestPatchData)
end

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

function Placement.Density(Value): number
	return if Value == 2 or Value == 4 or Value == 8 then Value else 1
end

function Placement.Tier(Candidate): number
	return Placement.Density(Candidate[9]) -- Old candidate lists are always baseline.
end

-- Fixed world-coordinate Perlin layers: broad stands, smaller gaps and soft edges.
-- Clearings are independent of density and tile traversal order.
function Placement.ForestWeight(X: number, Z: number, Seed: number): number
	local Offset = Placement.Random(0, 0, Seed, 21) * 1000 + 0.37
	local Broad = math.noise(X / 650 + Offset, Z / 650 - Offset, 0.71)
	local Detail = math.noise(X / 180 - Offset, Z / 180 + Offset, 1.93)
	local Small = math.noise(X / 75 + Offset, Z / 75 + Offset, 3.17)
	return math.clamp((Broad * 0.65 + Detail * 0.25 + Small * 0.1 + 0.2) / 0.3, 0, 1)
end

-- Ordered slots: 1 -> 1x, 2 -> 2x, 3/4 -> 4x, 5..8 -> 8x.
-- Minimum spacing uses a world-coordinate halo, including unloaded neighbor tiles.
-- Lower slots always win, so higher density never displaces baseline positions.
local function Points(Seed)
	local Cache = {}
	local function Point(Column, Row, Slot)
		local Key = Column .. ":" .. Row .. ":" .. Slot
		if Cache[Key] then return Cache[Key] end
		local Channel = (Slot - 1) * 30
		local X = (Column + 0.2 + 0.6 * Placement.Random(Column, Row, Seed, Channel + 1)) * Placement.CellMeters
		local Z = (Row + 0.2 + 0.6 * Placement.Random(Column, Row, Seed, Channel + 2)) * Placement.CellMeters
		local Weight = Placement.ForestWeight(X, Z, Seed)
		local Value = {X = X, Z = Z, Key = Key, Slot = Slot,
			Priority = Placement.Random(Column, Row, Seed, Channel + 22),
			Eligible = Weight > 0 and Placement.Random(Column, Row, Seed, Channel + 23) < Weight}
		Cache[Key] = Value
		return Value
	end
	return function(Column, Row, Slot)
		local Current = Point(Column, Row, Slot)
		if not Current.Eligible then return nil end
		local Spacing = if Slot > 4 then Placement.DenseSpacingMeters else Placement.MinSpacingMeters
		for R = Row - 1, Row + 1 do for C = Column - 1, Column + 1 do for S = 1, Slot do
			local Other = Point(C, R, S)
			local Earlier = S < Slot or (S == Slot and (Other.Priority < Current.Priority
				or (Other.Priority == Current.Priority and Other.Key < Current.Key)))
			if Other.Eligible and Earlier and (Current.X - Other.X)^2 + (Current.Z - Other.Z)^2 < Spacing^2 then return nil end
		end end end
		return Current
	end
end

function Placement.Species(Class: number, Surface: string, Elevation: number, Slope: number, Biome, Choice: number): string?
	if Surface == "Water" or Slope > 0.65 then return nil end
	if Surface == "Snow" or Class == 70 then
		if Biome.Tree == "Pine" and Elevation <= Biome.MaxTreeElevation
			and ((Class == 10 and Choice < 0.65) or (Class == 70 and Choice < 0.15)) then return "Pine" end
		return nil
	end
	if Class == 10 and Elevation <= Biome.MaxTreeElevation and Choice < 0.65 then return Biome.Tree end
	if Class == 20 and Choice < 0.2 then
		return if Biome.Cactus and Elevation < 1500 then "Cactus" else "Shrub"
	end
	if Class == 30 and Choice < 0.06 then return "Shrub" end
	return nil
end

-- Conservative triangle bounds; insertion order preserves the original first-face
-- choice at shared edges, overlaps and duplicate faces. Local to one planning call.
local function SurfaceIndex(Mesh, Checkpoint)
	local Cell = Placement.CellMeters
	local Width = math.max(1, math.ceil(Mesh.Tile.Size / Cell))
	local Padding = 1e-7 * math.max(1, Mesh.Tile.Size)
	local Buckets = {}
	local References = 0
	for Face = 1, Mesh.SurfaceTriangleCount do
		local Offset = (Face - 1) * 3
		local A, B, C = Mesh.Positions[Mesh.Indices[Offset + 1]], Mesh.Positions[Mesh.Indices[Offset + 2]], Mesh.Positions[Mesh.Indices[Offset + 3]]
		local MinColumn = math.clamp(math.floor((math.min(A.X, B.X, C.X) - Padding) / Cell), 0, Width - 1)
		local MaxColumn = math.clamp(math.floor((math.max(A.X, B.X, C.X) + Padding) / Cell), 0, Width - 1)
		local MinRow = math.clamp(math.floor((math.min(A.Z, B.Z, C.Z) - Padding) / Cell), 0, Width - 1)
		local MaxRow = math.clamp(math.floor((math.max(A.Z, B.Z, C.Z) + Padding) / Cell), 0, Width - 1)
		for Row = MinRow, MaxRow do
			for Column = MinColumn, MaxColumn do
				local Key = Row * Width + Column + 1
				local Bucket = Buckets[Key]
				if not Bucket then Bucket = {}; Buckets[Key] = Bucket end
				table.insert(Bucket, Face)
				References += 1
				if References % 128 == 0 then Checkpoint() end
			end
		end
		if Face % 128 == 0 then Checkpoint() end
	end
	return Buckets, Width
end

function Placement.Plan(Mesh, Settings, Biome, Checkpoint)
	local Streams = if Mesh.Streams then (StreamModule or require(script.Parent.StreamData)) else nil
	local NearStream = if Streams then Streams.NearIndex(Mesh.Streams, 2, Checkpoint) else nil
	local Result = {}
	local Ground = {}
	if not Mesh.FaceLandCover then return Result, Ground end
	local Tile, Cell = Mesh.Tile, Placement.CellMeters
	local Buckets, Width = SurfaceIndex(Mesh, Checkpoint)
	local StreamBuckets = if Mesh.StreamMesh then SurfaceIndex(Mesh.StreamMesh, Checkpoint) else nil
	local Point = Points(Settings.TerrainSeed)
	local Forest, Layer
	if Settings.FoliageForestPatch then
		Forest = ForestModule or require(script.Parent.ForestPatch)
		Layer = ForestLayer or require(script.Parent.ForestPatchData)
		if Settings.Latitude ~= Layer.Latitude or Settings.Longitude ~= Layer.Longitude then Forest,Layer=nil,nil end
	end
	local Potentials = {}
	for Slot=1,8 do
		for Row=math.floor(Tile.MinZ/Cell),math.ceil((Tile.MinZ+Tile.Size)/Cell)-1 do
			for Column=math.floor(Tile.MinX/Cell),math.ceil((Tile.MinX+Tile.Size)/Cell)-1 do
				local Potential=Point(Column,Row,Slot)
				if Potential and (not Forest or Forest.Distance(Layer,Potential.X,Potential.Z)==nil) then
					Potential.Column,Potential.Row=Column,Row
					table.insert(Potentials,Potential)
				end
				Checkpoint()
			end
		end
	end
	if Forest then
		for _,Potential in Forest.Points(Layer,Tile,Settings.TerrainSeed,Placement.Random,Checkpoint) do table.insert(Potentials,Potential) end
	end
	local GroundTriangles = {}
	local Tests = 0
	for _,Potential in Potentials do
			local Column,Row,Slot=Potential.Column,Potential.Row,Potential.Slot
			Checkpoint()
			local X, Z = Potential.X, Potential.Z
			if NearStream and NearStream(X, Z) then continue end
			if X >= Tile.MinX and X < Tile.MinX + Tile.Size and Z >= Tile.MinZ and Z < Tile.MinZ + Tile.Size then
				local LocalX, LocalZ = X - Tile.MinX, Z - Tile.MinZ
				local Key = math.floor(LocalZ / Cell) * Width + math.floor(LocalX / Cell) + 1
				for _, Face in Buckets[Key] or {} do
					Tests += 1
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
								Placement.Random(Column, Row, Settings.TerrainSeed, (Slot - 1) * 30 + 3))
							if Potential.EdgeDistance then
								Species=if (Mesh.FaceLandCover[Face]==10 or Mesh.FaceLandCover[Face]==30)
									and Mesh.FaceSurfaces[Face]=="Grass" and Y<=Biome.MaxTreeElevation and Slope<=0.65 then "Pine" else nil
							end
							if Species and #Result < (if Forest then Forest.MaxPerTile else Placement.MaxPerTile) then
								table.insert(Result, {Species, X, Y, Z, Placement.Random(Column, Row, Settings.TerrainSeed, 4) * math.pi * 2,
									0.8 + Placement.Random(Column, Row, Settings.TerrainSeed, 5) * 0.4,
									-- Optional fields keep the original six-field candidate readable.
									Mesh.FaceSurfaces[Face], if Mesh.FaceRgb then Mesh.FaceRgb[Face] else -1,
									if Slot <= 2 then Slot elseif Slot <= 4 then 4 else 8, Potential.Key, Potential.EdgeDistance})
								if Settings.FoliageFootprintStuds then
									local Radius = Settings.FoliageFootprintStuds / Settings.StudsPerMeter
									local Seen, Faces = {}, {}
									for GroundRow = math.max(0, math.floor((LocalZ - Radius) / Cell)), math.min(Width - 1, math.floor((LocalZ + Radius) / Cell)) do
										for GroundColumn = math.max(0, math.floor((LocalX - Radius) / Cell)), math.min(Width - 1, math.floor((LocalX + Radius) / Cell)) do
											for _, GroundFace in Buckets[GroundRow * Width + GroundColumn + 1] or {} do
												if not Seen[GroundFace] then Seen[GroundFace] = true; table.insert(Faces, GroundFace) end
											end
										end
									end
									table.sort(Faces)
									local Triangles = {}
									for _, GroundFace in Faces do
										local Triangle = GroundTriangles[GroundFace]
										if not Triangle then
										Triangle = {}
										for Corner = 1, 3 do
											local Point = Mesh.Positions[Mesh.Indices[(GroundFace - 1) * 3 + Corner]]
											table.insert(Triangle, Point.X + Tile.MinX); table.insert(Triangle, Point.Y); table.insert(Triangle, Point.Z + Tile.MinZ)
										end
										Triangle[10] = if Mesh.FaceSurfaces[GroundFace] == "Water" then 1 else 0
										GroundTriangles[GroundFace] = Triangle
										end
										table.insert(Triangles, Triangle)
									end
									if StreamBuckets then
										local StreamSeen = {}
										for StreamRow = math.max(0, math.floor((LocalZ - Radius) / Cell)), math.min(Width - 1, math.floor((LocalZ + Radius) / Cell)) do
											for StreamColumn = math.max(0, math.floor((LocalX - Radius) / Cell)), math.min(Width - 1, math.floor((LocalX + Radius) / Cell)) do
												for _, StreamFace in StreamBuckets[StreamRow * Width + StreamColumn + 1] or {} do
													if not StreamSeen[StreamFace] then
														StreamSeen[StreamFace] = true
														local StreamKey = "stream:" .. StreamFace
														local Triangle = GroundTriangles[StreamKey]
														if not Triangle then
															Triangle = {}
															for Corner = 1, 3 do
																local P = Mesh.StreamMesh.Positions[Mesh.StreamMesh.Indices[(StreamFace - 1) * 3 + Corner]]
																table.insert(Triangle, P.X + Tile.MinX); table.insert(Triangle, P.Y); table.insert(Triangle, P.Z + Tile.MinZ)
															end
															Triangle[10] = 1; GroundTriangles[StreamKey] = Triangle
														end
														table.insert(Triangles, Triangle)
													end
												end
											end
										end
									end
									table.insert(Ground, Triangles)
								end
							end
							break
						end
					end
					if Tests % 128 == 0 then Checkpoint() end
				end
			end
			Checkpoint()
	end
	return Result, Ground
end
return table.freeze(Placement)
