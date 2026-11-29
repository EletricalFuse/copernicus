--!strict

local Types = require(script.Parent.Types)
local Rules = require(script.Parent.AppearanceRules)
local WaterColors = require(script.Parent.WaterColorLookup)

local SurfaceAppearance = {}

function SurfaceAppearance.Sample(Grid, East: number, South: number, WaterOnly: boolean?): (number, number, number?)
	local Column = math.clamp((East - Grid.MinX) / Grid.Spacing, 0, Grid.Width - 1)
	local Row = math.clamp((South - Grid.MinZ) / Grid.Spacing, 0, Grid.Height - 1)
	local Appearance = Grid.Appearance
	local Class = Appearance.Classes[math.floor(Row + 0.5) * Grid.Width + math.floor(Column + 0.5) + 1]
	local Left, Top = math.min(math.floor(Column), Grid.Width - 2), math.min(math.floor(Row), Grid.Height - 2)
	local FractionX, FractionZ = Column - Left, Row - Top
	local Red, Green, Blue, Coverage = 0, 0, 0, 0
	for Corner = 0, 3 do
		local OffsetX, OffsetZ = Corner % 2, math.floor(Corner / 2)
		local Weight = (if OffsetX == 0 then 1 - FractionX else FractionX)
			* (if OffsetZ == 0 then 1 - FractionZ else FractionZ)
		if Weight > 0 then
			local Index = (Top + OffsetZ) * Grid.Width + Left + OffsetX + 1
			local Color = Appearance.Rgb[Index]
			if WaterOnly then
				-- The OSM mask defines geometry; only valid water pixels may supply its color.
				if Appearance.Classes[Index] ~= 80 or Color == -1 then continue end
			elseif Color == -1 then
				return Class, -1
			end
			Coverage += Weight
			Red += math.floor(Color / 65536) * Weight
			Green += math.floor(Color / 256) % 256 * Weight
			Blue += Color % 256 * Weight
		end
	end
	-- Require majority water support, then renormalize without mixing in shore pixels.
	if WaterOnly and Coverage < 0.5 then return Class, -1, 0 end
	if WaterOnly then return Class, Rules.Pack(Red / Coverage, Green / Coverage, Blue / Coverage), Coverage end
	return Class, Rules.Pack(Red, Green, Blue)
end

function SurfaceAppearance.Apply(Mesh: Types.MeshData, Grid: Types.ElevationGrid, Checkpoint: Types.Checkpoint, Water, LakeColors)
	assert(Grid.Appearance, "Dual-channel rendering requires an appearance grid")
	local FaceSurfaces = Mesh.FaceSurfaces :: {string}
	local Colors, Classes = {}, {}
	local Counts = {ImageryFaces = 0, PaletteFaces = 0, ClassFallbackFaces = 0, MaskedWaterFaces = 0,
		WaterImageryFaces = 0, WaterInterpolatedFaces = 0, WaterPaletteFaces = 0}
	for Offset = 1, #Mesh.Indices, 3 do
		local Face = (Offset + 2) / 3
		local Surface = FaceSurfaces[Face]
		local Class, Color = 0, Rules.PaletteColor(Surface)
		if Face <= Mesh.SurfaceTriangleCount then
			local First, Second, Third = Mesh.Indices[Offset], Mesh.Indices[Offset + 1], Mesh.Indices[Offset + 2]
			local FirstPoint, SecondPoint, ThirdPoint = Mesh.Positions[First], Mesh.Positions[Second], Mesh.Positions[Third]
			Class, Color = SurfaceAppearance.Sample(Grid,
				Mesh.Tile.MinX + (FirstPoint.X + SecondPoint.X + ThirdPoint.X) / 3,
				Mesh.Tile.MinZ + (FirstPoint.Z + SecondPoint.Z + ThirdPoint.Z) / 3,
				Surface == "Water"
			)
			if Surface == "Water" then
				Class = 80
				Counts.MaskedWaterFaces += 1
				if Color == -1 then
					local X, Z = (FirstPoint.X + SecondPoint.X + ThirdPoint.X) / 3,
						(FirstPoint.Z + SecondPoint.Z + ThirdPoint.Z) / 3
					local BodyIndex = WaterColors.BodyAt(Water, X, Z)
					Color = WaterColors.Sample(LakeColors, BodyIndex, Mesh.Tile.MinX + X, Mesh.Tile.MinZ + Z)
					if Color == -1 then
						Color = Rules.PaletteColor("Water")
						Counts.WaterPaletteFaces += 1
					else
						Counts.WaterInterpolatedFaces += 1
					end
				else
					Counts.WaterImageryFaces += 1
				end
			else
				Surface = Rules.Surface(Class, (FirstPoint.Y + SecondPoint.Y + ThirdPoint.Y) / 3,
					(Mesh.Normals[First].Y + Mesh.Normals[Second].Y + Mesh.Normals[Third].Y) / 3)
				if Class == 0 or Class == 80 then Counts.ClassFallbackFaces += 1 end
				if Color == -1 then
					Color = Rules.PaletteColor(Surface)
					Counts.PaletteFaces += 1
				else
					Counts.ImageryFaces += 1
				end
			end
		end
		Colors[Face], Classes[Face], FaceSurfaces[Face] = Color, Class, Surface
		if Face % 32 == 0 then Checkpoint() end
	end
	Mesh.FaceRgb = Colors
	Mesh.FaceLandCover = Classes
	Mesh.AppearanceCounts = Counts
end

return table.freeze(SurfaceAppearance)
