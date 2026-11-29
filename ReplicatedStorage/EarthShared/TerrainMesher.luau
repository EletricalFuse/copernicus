--!strict

local GridMesher = require(script.Parent.GridMesher)
local IrregularMesher = require(script.Parent.IrregularMesher)

local TerrainMesher = {}

function TerrainMesher.Build(Data, Settings, Checkpoint, Profile)
	if Settings.Mesher == "Grid" then
		return GridMesher.Build(Data, Settings, Checkpoint, Profile)
	end
	assert(Settings.Mesher == "Irregular", "Unknown terrain mesher")
	return IrregularMesher.Build(Data, Settings, Checkpoint, Profile)
end

return table.freeze(TerrainMesher)
