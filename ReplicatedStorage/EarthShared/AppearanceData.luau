--!strict

local AppearanceData = {}
local Classes = table.freeze({[0] = true, [10] = true, [20] = true, [30] = true, [40] = true,
	[50] = true, [60] = true, [70] = true, [80] = true, [90] = true, [95] = true, [100] = true})

local function Integer(Value, Minimum, Maximum)
	return type(Value) == "number" and Value % 1 == 0 and Value >= Minimum and Value <= Maximum
end

function AppearanceData.Validate(Manifest, Mode)
	local Appearance = Manifest.Appearance
	if Mode ~= "Dual" then
		assert(Appearance == nil, "Unexpected appearance snapshot")
		return
	end
	assert(type(Appearance) == "table" and Appearance.Version == 1 and Appearance.Mode == "Dual",
		"Missing dual-channel appearance snapshot")
	assert(Appearance.LandCover == "ESA WorldCover 2021 v200"
		and Appearance.Imagery == "ESA WorldCover Sentinel-2 2021 RGBNIR v200", "Unknown appearance source")
	for _, Name in {"Attribution", "ColorTransform", "Sampling", "MissingPolicy", "RetrievedUtc"} do
		assert(type(Appearance[Name]) == "string" and #Appearance[Name] > 0 and #Appearance[Name] <= 1024,
			"Missing appearance provenance")
	end
	for _, Name in {"ClassSha256", "RgbSha256"} do
		local Hash = Appearance[Name]
		assert(type(Hash) == "string" and #Hash == 64 and string.match(Hash, "^[a-f0-9]+$"), "Invalid appearance identity")
	end
	local Width = (Manifest.MaxX - Manifest.MinX) / Manifest.Spacing + 3
	assert(Appearance.SampleCount == Width * Width, "Appearance extent mismatch")
	for _, Name in {"LandCoverValidSamples", "ImageryValidSamples"} do
		assert(Integer(Appearance[Name], 1, Appearance.SampleCount), "Invalid appearance coverage")
	end
	assert(type(Appearance.PreparationMilliseconds) == "number" and Appearance.PreparationMilliseconds >= 0
		and Appearance.PreparationMilliseconds < math.huge, "Invalid appearance preparation time")
end

function AppearanceData.ValidateGrid(Grid, Mode)
	local Appearance = Grid.Appearance
	if Mode ~= "Dual" then
		assert(Appearance == nil, "Unexpected tile appearance")
		return
	end
	local Count = Grid.Width * Grid.Height
	assert(type(Appearance) == "table" and type(Appearance.Classes) == "table" and type(Appearance.Rgb) == "table"
		and #Appearance.Classes == Count and #Appearance.Rgb == Count, "Invalid appearance grid dimensions")
	for Index = 1, Count do
		assert(Classes[Appearance.Classes[Index]] == true, "Invalid land-cover class")
		assert(Integer(Appearance.Rgb[Index], -1, 16777215), "Invalid imagery color")
	end
end

return table.freeze(AppearanceData)
