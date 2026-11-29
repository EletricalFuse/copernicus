--!strict

local ShorelineBlend = {}

local function DistanceSquared(Position, First, Second)
	local DeltaX, DeltaZ = Second.X - First.X, Second.Z - First.Z
	local Fraction = math.clamp(((Position.X - First.X) * DeltaX + (Position.Z - First.Z) * DeltaZ)
		/ (DeltaX * DeltaX + DeltaZ * DeltaZ), 0, 1)
	return (Position.X - First.X - DeltaX * Fraction) ^ 2 + (Position.Z - First.Z - DeltaZ * Fraction) ^ 2
end

function ShorelineBlend.New(Faces, Width, Checkpoint)
	local Bodies, Seen = {}, {}
	for Index, Face in Faces do
		local Body = Seen[Face.BodyIndex]
		if not Body then
			Body = {Height = Face.Height, Faces = {}}
			Seen[Face.BodyIndex] = Body
			table.insert(Bodies, Body)
		end
		table.insert(Body.Faces, Face)
		if Index % 32 == 0 then Checkpoint() end
	end
	local Checks = 0

	return function(Position, Height)
		if Width == 0 then return Height end
		local WeightTotal, Adjustment = 1, 0
		for _, Body in Bodies do
			local Nearest = Width * Width
			for _, Face in Body.Faces do
				local Horizontal = math.max(Face.MinX - Position.X, 0, Position.X - Face.MaxX)
				local Vertical = math.max(Face.MinZ - Position.Z, 0, Position.Z - Face.MaxZ)
				if Horizontal * Horizontal + Vertical * Vertical < Nearest then
					for Index = 1, 3 do
						Nearest = math.min(Nearest, DistanceSquared(Position, Face.Points[Index], Face.Points[Index % 3 + 1]))
					end
				end
				Checks += 1
				if Checks % 64 == 0 then Checkpoint() end
			end
			if Nearest <= 0.000000000004 then return Body.Height end
			if Nearest < Width * Width then
				local Fraction = math.sqrt(Nearest) / Width
				local Ramp = Fraction * Fraction * (3 - 2 * Fraction)
				local Weight = (1 - Ramp) / Ramp
				Adjustment += (Body.Height - Height) * Weight
				WeightTotal += Weight
			end
		end
		return Height + Adjustment / WeightTotal
	end
end

return table.freeze(ShorelineBlend)
