--!strict

local Resolution = {
	DefaultSpacing = 120,
	Presets        = table.freeze({Low = 240, Default = 120, High = 60}),
}

function Resolution.ElevationSpacing(MeshSpacing: number): number
	assert(table.find({60, 120, 240}, MeshSpacing), "Choose HTTP sample spacing of 60, 120, or 240 meters")
	return math.min(MeshSpacing, Resolution.DefaultSpacing)
end

return table.freeze(Resolution)
