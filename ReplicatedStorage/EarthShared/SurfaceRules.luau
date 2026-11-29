--!strict

local SurfaceRules = {
	Palette = table.freeze({
		table.freeze({0.42, 0.46, 0.36}),
		table.freeze({0.42, 0.40, 0.38}),
		table.freeze({0.87, 0.92, 0.96}),
		table.freeze({0.10, 0.43, 0.66}),
	}),

	SnowElevationMeters = 3800,
	RockNormalThreshold = 0.72,
	SurfaceTypes        = table.freeze({"Grass", "Rock", "Snow", "Water"}),
}

function SurfaceRules.Classify(Elevation: number, NormalY: number): number
	if NormalY < SurfaceRules.RockNormalThreshold then
		return 2
	end

	if Elevation >= SurfaceRules.SnowElevationMeters then
		return 3
	end

	return 1
end

function SurfaceRules.ClassifySurface(Elevation: number, NormalY: number): string
	return SurfaceRules.SurfaceTypes[SurfaceRules.Classify(Elevation, NormalY)]
end

return table.freeze(SurfaceRules)
