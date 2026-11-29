--!strict
-- Curated prototype regions, not a climate/species distribution dataset.
local Rules = {Version = 1}
function Rules.Resolve(Latitude: number, Longitude: number)
	if Latitude >= 46 and Latitude <= 47 and Longitude >= 7 and Longitude <= 9 then
		return {Version = 1, Id = "alps-prototype", Tree = "Pine", MaxTreeElevation = 2100}
	elseif Latitude >= 46 and Latitude <= 47.5 and Longitude >= -122.5 and Longitude <= -121 then
		return {Version = 1, Id = "rainier-prototype", Tree = "Pine", MaxTreeElevation = 1900}
	elseif Latitude >= 32 and Latitude <= 33.5 and Longitude >= -113 and Longitude <= -111 then
		return {Version = 1, Id = "sonoran-prototype", Tree = "GenericTree", Cactus = true, MaxTreeElevation = 2200}
	end
	return {Version = 1, Id = "unknown", Tree = "GenericTree", MaxTreeElevation = 2500}
end
return table.freeze(Rules)
