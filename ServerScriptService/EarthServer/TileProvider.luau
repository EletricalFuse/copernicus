--!strict

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("EarthShared")
local Types = require(Shared.Types)

local TileProvider = {}
TileProvider.__index = TileProvider

function TileProvider.New(Grid: Types.ElevationGrid)
	assert(type(Grid.Width) == "number" and type(Grid.Height) == "number"
		and Grid.Width >= 2 and Grid.Height >= 2 and Grid.Width <= 1024 and Grid.Height <= 1024
		and Grid.Width % 1 == 0 and Grid.Height % 1 == 0 and Grid.Spacing > 0, "Invalid DEM dimensions")
	assert(type(Grid.Heights) == "table", "DEM is missing its elevation array")
	assert(#Grid.Heights == Grid.Width * Grid.Height, "Invalid DEM sample count")

	for _, Height in Grid.Heights do
		assert(type(Height) == "number" and Height == Height and math.abs(Height) < 10000
			and Height >= Grid.MinElevation and Height <= Grid.MaxElevation, "DEM contains invalid elevation")
	end

	return setmetatable({Grid = Grid}, TileProvider)
end

function TileProvider:Validate(Tiles: {Types.Tile}, Settings: Types.Settings)
	local Grid = self.Grid
	local Ratio = Settings.SampleSpacingMeters / Grid.Spacing

	assert(
		Ratio >= 1 and Ratio % 1 == 0 and math.log(Ratio, 2) % 1 < 1e-8,
		"Use source spacing times a power of two; denser samples do not add real DEM detail"
	)

	local MaxX = Grid.MinX + (Grid.Width - 1) * Grid.Spacing
	local MaxZ = Grid.MinZ + (Grid.Height - 1) * Grid.Spacing

	for _, Tile in Tiles do
		assert(
			Tile.MinX >= Grid.MinX and Tile.MinZ >= Grid.MinZ
				and Tile.MinX + Tile.Size <= MaxX and Tile.MinZ + Tile.Size <= MaxZ,
			"Region extends outside the bundled Mount Rainier DEM; fetch a larger dataset first"
		)
	end
end

function TileProvider:GetTile(Tile: Types.Tile): Types.TileData
	return {
		Tile = Tile,
		Grid = self.Grid,
	}
end

return TileProvider
