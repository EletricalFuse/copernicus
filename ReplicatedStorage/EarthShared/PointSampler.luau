--!strict

local Types = require(script.Parent.Types)
local Geometry = require(script.Parent.PlanarGeometry)

local PointSampler = {MinimumSeparation = 0.7}

function PointSampler.Generate(Data: Types.TileData, Settings: Types.Settings, Checkpoint: Types.Checkpoint)
	local Segments = Data.Tile.Size / Settings.SampleSpacingMeters
	assert(Segments >= 1 and Segments <= Geometry.MaxSegments and Segments % 1 == 0, "Invalid irregular sampling density")
	local Units = Geometry.UnitsPerSample
	local Limit = Segments * Units
	local Points: {Types.Point2} = {}
	local Perimeter = {}
	local Buckets: {[number]: {Types.Point2}} = {}
	local Minimum = PointSampler.MinimumSeparation * Units
	local CellSize = Minimum / math.sqrt(2)
	local Columns = math.floor(Limit / CellSize) + 1

	local function Insert(Horizontal, Vertical)
		local Point = {X = Horizontal, Z = Vertical}
		table.insert(Points, Point)
		local Key = math.floor(Vertical / CellSize) * Columns + math.floor(Horizontal / CellSize)
		local Bucket = Buckets[Key]
		if not Bucket then
			Bucket = {}
			Buckets[Key] = Bucket
		end
		table.insert(Bucket, Point)
	end

	for Step = 0, Segments - 1 do Insert(Step * Units, 0) end
	for Step = 0, Segments - 1 do Insert(Limit, Step * Units) end
	for Step = Segments, 1, -1 do Insert(Step * Units, Limit) end
	for Step = Segments, 1, -1 do Insert(0, Step * Units) end
	for Index = 1, #Points do table.insert(Perimeter, Index) end

	if Segments == 1 then
		Checkpoint()
		return Points, Perimeter
	end

	Insert(Limit / 2, Limit / 2)
	local State = Settings.TerrainSeed
	local Identity = string.format("%.8f/%.8f/%d/%d/%g", Data.Grid.Latitude, Data.Grid.Longitude,
		Data.Tile.Column, Data.Tile.Row, Data.Tile.Size)
	for Index = 1, #Identity do
		State = (State * 131 + string.byte(Identity, Index)) % 2147483647
	end
	State = math.max(1, State)

	local function RandomUnit()
		State = State * 48271 % 2147483647
		return (State - 1) / 2147483646
	end

	local Margin = math.ceil(Minimum)
	local Target = (Segments + 1) ^ 2
	local Attempts = 0
	while #Points < Target do
		Attempts += 1
		assert(Attempts <= Target * 128, "Irregular point placement exhausted its attempt budget")
		local Horizontal = Margin + math.floor(RandomUnit() * (Limit - 2 * Margin + 1))
		local Vertical = Margin + math.floor(RandomUnit() * (Limit - 2 * Margin + 1))
		local Column, Row = math.floor(Horizontal / CellSize), math.floor(Vertical / CellSize)
		local Accept = true
		for NearbyRow = math.max(0, Row - 2), math.min(Columns - 1, Row + 2) do
			for NearbyColumn = math.max(0, Column - 2), math.min(Columns - 1, Column + 2) do
				local Bucket = Buckets[NearbyRow * Columns + NearbyColumn]
				if Bucket then
					for _, Existing in Bucket do
						local DeltaX, DeltaZ = Existing.X - Horizontal, Existing.Z - Vertical
						if DeltaX * DeltaX + DeltaZ * DeltaZ < Minimum * Minimum then
							Accept = false
							break
						end
					end
				end
				if not Accept then break end
			end
			if not Accept then break end
		end
		if Accept then Insert(Horizontal, Vertical) end
		if Attempts % 32 == 0 then Checkpoint() end
	end
	Checkpoint()
	return Points, Perimeter
end

return table.freeze(PointSampler)
