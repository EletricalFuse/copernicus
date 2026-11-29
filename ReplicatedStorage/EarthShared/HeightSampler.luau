--!strict

local Types = require(script.Parent.Types)

local HeightSampler = {}

function HeightSampler.Sample(Grid: Types.ElevationGrid, East: number, South: number): number
	local Column = (East - Grid.MinX) / Grid.Spacing
	local Row = (South - Grid.MinZ) / Grid.Spacing

	assert(
		Column >= -1e-6 and Column <= Grid.Width - 1 + 1e-6
			and Row >= -1e-6 and Row <= Grid.Height - 1 + 1e-6,
		"Requested elevation is outside the bundled DEM"
	)

	Column = math.clamp(Column, 0, Grid.Width - 1)
	Row    = math.clamp(Row, 0, Grid.Height - 1)

	local ColumnLow = math.min(math.floor(Column), Grid.Width - 2)
	local RowLow = math.min(math.floor(Row), Grid.Height - 2)
	local BlendX, BlendZ = Column - ColumnLow, Row - RowLow
	local Index = RowLow * Grid.Width + ColumnLow + 1

	local Top = Grid.Heights[Index] * (1 - BlendX) + Grid.Heights[Index + 1] * BlendX
	local Bottom = Grid.Heights[Index + Grid.Width] * (1 - BlendX) + Grid.Heights[Index + Grid.Width + 1] * BlendX

	return Top * (1 - BlendZ) + Bottom * BlendZ
end

function HeightSampler.Normal(Grid: Types.ElevationGrid, East: number, South: number): Types.Point
	local West = math.max(Grid.MinX, East - Grid.Spacing)
	local Right = math.min(Grid.MinX + (Grid.Width - 1) * Grid.Spacing, East + Grid.Spacing)
	local North = math.max(Grid.MinZ, South - Grid.Spacing)
	local Bottom = math.min(Grid.MinZ + (Grid.Height - 1) * Grid.Spacing, South + Grid.Spacing)

	local SlopeX = (HeightSampler.Sample(Grid, Right, South) - HeightSampler.Sample(Grid, West, South)) / (Right - West)
	local SlopeZ = (HeightSampler.Sample(Grid, East, Bottom) - HeightSampler.Sample(Grid, East, North)) / (Bottom - North)
	local Length = math.sqrt(SlopeX * SlopeX + 1 + SlopeZ * SlopeZ)

	return {
		X = -SlopeX / Length,
		Y = 1 / Length,
		Z = -SlopeZ / Length,
	}
end

return table.freeze(HeightSampler)
