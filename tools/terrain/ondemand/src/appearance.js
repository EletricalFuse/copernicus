function Check(Condition, Message) {
	if (!Condition) throw new Error(Message);
}

const Classes = new Set([0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 95, 100]);

export function ValidateAppearance(Manifest) {
	const Appearance = Manifest.Appearance;
	if (Manifest.Request.AppearanceMode !== "Dual") {
		Check(Appearance === undefined, "Unexpected appearance snapshot");
		return;
	}
	Check(Appearance?.Version === 1 && Appearance.Mode === "Dual", "Missing dual-channel snapshot");
	Check(Appearance.LandCover === "ESA WorldCover 2021 v200"
		&& Appearance.Imagery === "ESA WorldCover Sentinel-2 2021 RGBNIR v200", "Unexpected appearance sources");
	for (const Field of ["Attribution", "ColorTransform", "Sampling", "MissingPolicy", "RetrievedUtc"]) {
		Check(typeof Appearance[Field] === "string" && Appearance[Field].length > 0 && Appearance[Field].length <= 1024,
			"Missing appearance provenance");
	}
	for (const Field of ["ClassSha256", "RgbSha256"]) Check(/^[a-f0-9]{64}$/.test(Appearance[Field]), "Invalid appearance identity");
	const Width = (Manifest.MaxX - Manifest.MinX) / Manifest.Spacing + 3;
	Check(Appearance.SampleCount === Width * Width, "Appearance sampling extent mismatch");
	for (const Field of ["LandCoverValidSamples", "ImageryValidSamples"]) {
		Check(Number.isSafeInteger(Appearance[Field]) && Appearance[Field] > 0 && Appearance[Field] <= Appearance.SampleCount,
			"Invalid appearance coverage");
	}
	Check(Number.isFinite(Appearance.PreparationMilliseconds) && Appearance.PreparationMilliseconds >= 0,
		"Invalid appearance preparation time");
	Check(Array.isArray(Appearance.Sources) && Appearance.Sources.length >= 2 && Appearance.Sources.length <= 8
		&& Appearance.Sources.every(Source => typeof Source === "string" && Source.length <= 512
			&& /^https:\/\/esa-worldcover(?:-s2)?\.s3\.eu-central-1\.amazonaws\.com\/.+\.tif$/.test(Source)),
		"Unexpected appearance source paths");
}

export function ValidateAppearanceGrid(Grid, Enabled) {
	const Appearance = Grid.Appearance;
	if (!Enabled) {
		Check(Appearance === undefined, "Unexpected tile appearance");
		return;
	}
	Check(Appearance && Array.isArray(Appearance.Classes) && Array.isArray(Appearance.Rgb)
		&& Appearance.Classes.length === Grid.Width * Grid.Height && Appearance.Rgb.length === Grid.Width * Grid.Height,
		"Invalid appearance grid dimensions");
	Check(Appearance.Classes.every(Value => Classes.has(Value)), "Invalid land-cover class");
	Check(Appearance.Rgb.every(Value => Number.isSafeInteger(Value) && Value >= -1 && Value <= 16777215), "Invalid imagery color");
}
