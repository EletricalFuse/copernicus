--!strict
local Grounding = {MarginStuds = 0.05}

function Grounding.Height(Triangles, X: number, Z: number): (number?, boolean?)
	for _, T in Triangles do
		local D = (T[6] - T[9]) * (T[1] - T[7]) + (T[7] - T[4]) * (T[3] - T[9])
		if math.abs(D) > 0.00001 then
			local U = ((T[6] - T[9]) * (X - T[7]) + (T[7] - T[4]) * (Z - T[9])) / D
			local V = ((T[9] - T[3]) * (X - T[7]) + (T[1] - T[7]) * (Z - T[9])) / D
			if U >= -1e-8 and V >= -1e-8 and U + V <= 1 + 1e-8 then
				return U * T[2] + V * T[5] + (1 - U - V) * T[8], T[10] == 1
			end
		end
	end
	return nil, nil
end

local function Clip(Polygon, Axis, Limit, Greater)
	local Output = {}
	if #Polygon == 0 then return Output end
	local Previous = Polygon[#Polygon]
	local WasInside = if Greater then Previous[Axis] >= Limit else Previous[Axis] <= Limit
	for _, Point in Polygon do
		local Inside = if Greater then Point[Axis] >= Limit else Point[Axis] <= Limit
		if Inside ~= WasInside then
			local T = (Limit - Previous[Axis]) / (Point[Axis] - Previous[Axis])
			table.insert(Output, {Previous[1] + (Point[1] - Previous[1]) * T,
				Previous[2] + (Point[2] - Previous[2]) * T, Previous[3] + (Point[3] - Previous[3]) * T})
		end
		if Inside then table.insert(Output, Point) end
		Previous, WasInside = Point, Inside
	end
	return Output
end

-- Base sits below the minimum of the clipped, piecewise-linear terrain.
function Grounding.Seat(Candidate, Triangles, Bounds, Settings)
	local Lowest = math.huge
	local Scale = Settings.StudsPerMeter
	for _, DX in {Bounds.MinX, (Bounds.MinX + Bounds.MaxX) / 2, Bounds.MaxX} do
		for _, DZ in {Bounds.MinZ, (Bounds.MinZ + Bounds.MaxZ) / 2, Bounds.MaxZ} do
			if math.abs(DX) > Settings.FootprintStuds or math.abs(DZ) > Settings.FootprintStuds then return nil, "Trunk exceeds supported footprint" end
			local Y, Water = Grounding.Height(Triangles, Candidate[2] + DX / Scale, Candidate[4] + DZ / Scale)
			if Y == nil then return nil, "Terrain footprint not available" end
			if Water then return nil, "Trunk overlaps lake" end
			Lowest = math.min(Lowest, Settings.WorldOffsetY + (Y - Settings.ElevationOriginMeters) * Scale * Settings.ElevationExaggeration)
		end
	end
	local MinX, MaxX = Candidate[2] + Bounds.MinX / Scale, Candidate[2] + Bounds.MaxX / Scale
	local MinZ, MaxZ = Candidate[4] + Bounds.MinZ / Scale, Candidate[4] + Bounds.MaxZ / Scale
	for _, T in Triangles do
		local Polygon = {{T[1], T[2], T[3]}, {T[4], T[5], T[6]}, {T[7], T[8], T[9]}}
		Polygon = Clip(Clip(Clip(Clip(Polygon, 1, MinX, true), 1, MaxX, false), 3, MinZ, true), 3, MaxZ, false)
		local Area = 0
		for Index, Point in Polygon do
			local Next = Polygon[Index % #Polygon + 1]
			Area += Point[1] * Next[3] - Next[1] * Point[3]
		end
		if math.abs(Area) > 1e-8 then
			if T[10] == 1 then return nil, "Trunk overlaps lake" end
			for _, Point in Polygon do
				Lowest = math.min(Lowest, Settings.WorldOffsetY + (Point[2] - Settings.ElevationOriginMeters) * Scale * Settings.ElevationExaggeration)
			end
		end
	end
	return Lowest - (Bounds.BaseMaxY or Bounds.MinY) - Grounding.MarginStuds, nil
end

-- Paired canopy models share an authored trunk-base pivot. Check the small
-- trunk footprint for water/support, but seat both variants at the same pivot.
function Grounding.PivotSeat(Candidate, Triangles, Bounds, Settings)
	local Support, Issue = Grounding.Seat(Candidate, Triangles, Bounds, Settings)
	if Support == nil then return nil, Issue end
	local Y, Water = Grounding.Height(Triangles, Candidate[2], Candidate[4])
	if Y == nil or Water then return nil, "Pivot terrain unavailable or water" end
	-- Keep tilted trunk corners seated on slopes, reducing burial from 0.05 to
	-- 0.01 studs. Use the outer trunk footprint even for foliage-only members.
	return Support + Grounding.MarginStuds - 0.01, nil
end

return table.freeze(Grounding)
