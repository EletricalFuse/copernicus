--!strict

local Types = require(script.Parent.Types)
local MeshAssembly = require(script.Parent.MeshAssembly)

local GridMesher = {}

function GridMesher.Build(
	Data: Types.TileData,
	Settings: Types.Settings,
	Checkpoint: Types.Checkpoint,
	Profile: Types.ComputeProfile?
): Types.MeshData
	local Spacing = Settings.SampleSpacingMeters
	local Segments = Data.Tile.Size / Spacing
	local Width = Segments + 1
	local Points, Indices, Perimeter = {}, {}, {}

	local function Triangle(First, Second, Third)
		table.insert(Indices, First)
		table.insert(Indices, Second)
		table.insert(Indices, Third)
	end

	if Profile then Profile:SetPhase("Points") end
	for Row = 0, Segments do
		for Column = 0, Segments do
			table.insert(Points, {X = Column * Spacing, Z = Row * Spacing})
		end
		Checkpoint()
	end

	if Profile then Profile:SetPhase("Triangulation") end
	for Row = 0, Segments - 1 do
		for Column = 0, Segments - 1 do
			local TopLeft = Row * Width + Column + 1
			Triangle(TopLeft, TopLeft + Width, TopLeft + 1)
			Triangle(TopLeft + 1, TopLeft + Width, TopLeft + Width + 1)
		end
		Checkpoint()
	end

	if Profile then Profile:SetPhase("Assembly") end
	for Column = 0, Segments - 1 do
		table.insert(Perimeter, Column + 1)
	end
	for Row = 0, Segments - 1 do
		table.insert(Perimeter, Row * Width + Width)
	end
	for Column = Segments, 1, -1 do
		table.insert(Perimeter, Segments * Width + Column + 1)
	end
	for Row = Segments, 1, -1 do
		table.insert(Perimeter, Row * Width + 1)
	end

	return MeshAssembly.Build(Data, Settings, Points, Indices, Perimeter, Checkpoint, Profile)
end

return table.freeze(GridMesher)
