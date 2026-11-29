--!strict

local SurfaceRules = require(script.Parent.SurfaceRules)

local AppearanceRules = {
	Palette = table.freeze({
		Grass = SurfaceRules.Palette[1],
		Rock  = SurfaceRules.Palette[2],
		Snow  = SurfaceRules.Palette[3],
		Water = SurfaceRules.Palette[4],
		Sand  = table.freeze({0.69, 0.61, 0.45}),
	}),
}

function AppearanceRules.Surface(Class: number, Height: number, NormalY: number): string
	if Class == 0 or Class == 80 then return SurfaceRules.ClassifySurface(Height, NormalY) end
	if Class == 70 then return "Snow" end
	if Class == 50 then return "Rock" end
	if Class == 60 then return if NormalY >= 0.94 then "Sand" else "Rock" end
	return if NormalY < SurfaceRules.RockNormalThreshold then "Rock" else "Grass"
end

function AppearanceRules.Pack(Red: number, Green: number, Blue: number): number
	return math.round(Red) * 65536 + math.round(Green) * 256 + math.round(Blue)
end

function AppearanceRules.PaletteColor(Surface: string): number
	local Color = AppearanceRules.Palette[Surface]
	return AppearanceRules.Pack(Color[1] * 255, Color[2] * 255, Color[3] * 255)
end

return table.freeze(AppearanceRules)
