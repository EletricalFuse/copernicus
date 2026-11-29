--!strict

local Types = require(script.Parent.Types)

local TileMath = {}

function TileMath.Plan(Settings: Types.Settings): {Types.Tile}
	local Radius = Settings.RegionRadiusMeters
	local Size = Settings.ChunkSizeMeters
	local Minimum = math.floor(-Radius / Size)
	local Maximum = math.ceil(Radius / Size) - 1

	assert((Maximum - Minimum + 1) ^ 2 <= 4096, "Region exceeds the tile planning budget")

	local Tiles = {}

	for Row = Minimum, Maximum do
		for Column = Minimum, Maximum do
			local ClosestX = math.clamp(0, Column * Size, (Column + 1) * Size)
			local ClosestZ = math.clamp(0, Row * Size, (Row + 1) * Size)

			if ClosestX * ClosestX + ClosestZ * ClosestZ > Radius * Radius then
				continue
			end

			table.insert(Tiles, table.freeze({
				Id     = string.format("%d:%d@%g", Column, Row, Size),
				Column = Column,
				Row    = Row,
				MinX   = Column * Size,
				MinZ   = Row * Size,
				Size   = Size,
			}))
		end
	end

	local Segments = Size / Settings.SampleSpacingMeters
	local TriangleCopies = if Settings.RenderMode == "Grouped" then 2 else 1
	assert(#Tiles <= Settings.MaxChunks, "Region exceeds MaxChunks; reduce its radius")
	assert(#Tiles * (2 * Segments * Segments + 8 * Segments + 2) * TriangleCopies <= Settings.MaxTriangles,
		"Region exceeds MaxTriangles; increase sample spacing or reduce its radius")

	table.sort(Tiles, function(Left, Right)
		local LeftDistance = (Left.MinX + Size / 2) ^ 2 + (Left.MinZ + Size / 2) ^ 2
		local RightDistance = (Right.MinX + Size / 2) ^ 2 + (Right.MinZ + Size / 2) ^ 2

		if LeftDistance == RightDistance then
			return Left.Id < Right.Id
		end

		return LeftDistance < RightDistance
	end)

	return Tiles
end

function TileMath.CacheKey(DatasetId: string, Tile: Types.Tile, Settings: Types.Settings): string
	return string.format(
		"mesh-v6/%s/%s/%s/%g/%g/%d/%s/%g%s",
		Settings.Mesher,
		DatasetId,
		Tile.Id,
		Settings.SampleSpacingMeters,
		Settings.CollisionDepthMeters,
		if Settings.Mesher == "Irregular" then Settings.TerrainSeed else 0,
		Settings.WaterMode,
		if Settings.WaterMode == "Lakes" then Settings.ShorelineBlendMeters else 0,
		(if Settings.AppearanceMode == "Dual" then "/appearance-v3" else "")
			.. (if Settings.StreamMode == "Prototype" then "/stream-color-v3/" .. Settings.StreamLayerId else "")
	)
end

return table.freeze(TileMath)
