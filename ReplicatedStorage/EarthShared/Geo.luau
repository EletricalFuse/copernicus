--!strict

local Types = require(script.Parent.Types)

local Geo = {EarthRadiusMeters = 6378137}

function Geo.ToLocal(
	Latitude: number,
	Longitude: number,
	OriginLatitude: number,
	OriginLongitude: number
): (number, number)
	local LongitudeDelta = (Longitude - OriginLongitude + 180) % 360 - 180
	local East = math.rad(LongitudeDelta) * Geo.EarthRadiusMeters * math.cos(math.rad(OriginLatitude))
	local South = -math.rad(Latitude - OriginLatitude) * Geo.EarthRadiusMeters

	return East, South
end

function Geo.ToGeographic(
	East: number,
	South: number,
	OriginLatitude: number,
	OriginLongitude: number
): (number, number)
	local Cosine = math.cos(math.rad(OriginLatitude))

	assert(math.abs(Cosine) > 0.001, "Local prototype projection does not support polar origins")

	local Latitude = OriginLatitude - math.deg(South / Geo.EarthRadiusMeters)
	local Longitude = OriginLongitude + math.deg(East / (Geo.EarthRadiusMeters * Cosine))

	return Latitude, (Longitude + 180) % 360 - 180
end

function Geo.ToStuds(Point: Types.Point, Settings: Types.Settings): Types.Point
	return {
		X = Settings.WorldOffsetX + Point.X * Settings.StudsPerMeter,
		Y = Settings.WorldOffsetY + (Point.Y - Settings.ElevationOriginMeters)
			* Settings.StudsPerMeter * Settings.ElevationExaggeration,
		Z = Settings.WorldOffsetZ + Point.Z * Settings.StudsPerMeter,
	}
end

return table.freeze(Geo)
