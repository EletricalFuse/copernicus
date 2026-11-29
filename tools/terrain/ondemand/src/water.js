function Check(Condition, Message) {
	if (!Condition) throw new Error("Invalid lake layer: " + Message);
}

export function ValidateWater(Manifest) {
	const Scale = Math.max(1, Math.floor(Manifest.RadiusMeters / 2000));
	const SampleBudget = ((Manifest.MaxX - Manifest.MinX) / Manifest.Spacing + 3) ** 2;
	const Water = Manifest.Water;
	if (Manifest.Request.WaterMode !== "Lakes") {
		Check(Water === undefined, "unexpected water on elevation-only snapshot");
		return;
	}
	Check(Water && Water.Version === 1 && Water.Mode === "Lakes" && Water.Provider === "OpenStreetMap", "schema");
	Check(Water.VerticalDatum === Manifest.VerticalDatum, "vertical reference mismatch");
	for (const Field of ["Source", "RetrievedUtc", "Attribution", "HeightMethod"]) {
		Check(typeof Water[Field] === "string" && Water[Field].length > 0 && Water[Field].length <= 1024, "provenance");
	}
	for (const Field of ["SourceSha256", "GeometrySha256"]) Check(/^[a-f0-9]{64}$/.test(Water[Field]), "identity");
	Check(Array.isArray(Water.Bodies) && Water.Bodies.length <= 32 * Scale && Array.isArray(Water.Skipped) && Water.Skipped.length <= 64 * Scale, "body budget");
	let Count = 0;
	const Seen = new Set();
	for (const Body of Water.Bodies) {
		Check(/^(way|relation)\/\d+$/.test(Body.Id) && !Seen.has(Body.Id), "body identity");
		Seen.add(Body.Id);
		Check(Number.isFinite(Body.Height) && Body.Height >= Manifest.MinElevation && Body.Height <= Manifest.MaxElevation, "height");
		Check(Number.isSafeInteger(Body.SampleCount) && Body.SampleCount >= 0 && Body.SampleCount <= SampleBudget
			&& Number.isFinite(Body.HeightSpreadMeters) && Body.HeightSpreadMeters >= 0 && Body.HeightSpreadMeters < 9500, "height provenance");
		Check(Array.isArray(Body.Triangles) && Body.Triangles.length > 0, "empty body");
		Count += Body.Triangles.length;
		Check(Count <= 512 * Scale, "triangle budget");
		for (const Face of Body.Triangles) {
			Check(Array.isArray(Face) && Face.length === 6 && Face.every((Value, Index) => Number.isFinite(Value)
				&& Value >= (Index % 2 ? Manifest.MinZ : Manifest.MinX) && Value <= (Index % 2 ? Manifest.MaxZ : Manifest.MaxX)
				&& Math.abs(Value * 100 - Math.round(Value * 100)) < 0.0001), "coordinates");
			Check((Face[2] - Face[0]) * (Face[5] - Face[1]) - (Face[3] - Face[1]) * (Face[4] - Face[0]) > 0.0001, "winding");
		}
	}
	for (const Entry of Water.Skipped) Check(typeof Entry.Id === "string" && Entry.Id.length < 100
		&& typeof Entry.Reason === "string" && Entry.Reason.length < 200, "omission diagnostics");
}
