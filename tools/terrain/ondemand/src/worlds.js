import {Check, Hash, HashPattern, Json, Plan, Radii, ReadJson, ValidateBundle, ValidateRequest} from "./contract.js";

// Separate from the v2 request identity: adapting an old snapshot never refreshes it.
export const WorldSchema = 1;
export const Recipe = "surface-foliage-v1";
export function Biome(Latitude, Longitude) {
	if (Latitude >= 46 && Latitude <= 47 && Longitude >= 7 && Longitude <= 9)
		return {Version: 1, Id: "alps-prototype", Tree: "Pine", MaxTreeElevation: 2100};
	if (Latitude >= 46 && Latitude <= 47.5 && Longitude >= -122.5 && Longitude <= -121)
		return {Version: 1, Id: "rainier-prototype", Tree: "Pine", MaxTreeElevation: 1900};
	if (Latitude >= 32 && Latitude <= 33.5 && Longitude >= -113 && Longitude <= -111)
		return {Version: 1, Id: "sonoran-prototype", Tree: "GenericTree", Cactus: true, MaxTreeElevation: 2200};
	return {Version: 1, Id: "unknown", Tree: "GenericTree", MaxTreeElevation: 2500};
}

async function ObjectJson(Environment, Key) {
	const Object = await Environment.DATA.get(Key);
	Check(Object, "Missing world dependency");
	return ReadJson(Object, 16777216);
}

async function Content(Coordinator, Prefix, Document) {
	const Id = await Hash(JSON.stringify(Document));
	await Coordinator.PutImmutable(`${Prefix}/${Id}.json`, Document);
	return Id;
}

// Keep the large-region adapter within the Roblox request timeout while bounding
// concurrent R2 work. The revision is still written only after all layers finish.
async function EachLimited(Items, Callback) {
	let Next = 0;
	await Promise.all(Array.from({length: Math.min(6, Items.length)}, async () => {
		while (Next < Items.length) {
			const Item = Items[Next++];
			await Callback(Item);
		}
	}));
}

export async function StageWorld(Coordinator, DatasetId) {
	Check(HashPattern.test(DatasetId), "Invalid dataset ID");
	const AdaptationKey = `world-adapter:1:${Recipe}:${DatasetId}`;
	const Existing = await Coordinator.Storage.get(AdaptationKey);
	if (Existing) return {Revision: Existing, ...await ObjectJson(Coordinator.Environment, `world-revisions/${Existing}.json`)};
	const Base = `datasets/${DatasetId}/`;
	const Manifest = await ObjectJson(Coordinator.Environment, Base + "manifest.json");
	Check(Manifest.Version === 2 && Radii.includes(Manifest.RadiusMeters), "World adapter requires a supported v2 snapshot");
	const Packs = {};
	await EachLimited([...new Set(Plan(Manifest.RadiusMeters).map(Tile => `packs/2/${Math.floor(Tile.Column / 2)}/${Math.floor(Tile.Row / 2)}.json`))], async Path => {
		const Object = await Coordinator.Environment.DATA.get(Base + Path);
		if (Object) Packs[Path] = await ReadJson(Object, 16777216);
	});
	ValidateBundle({Manifest, Packs}, Manifest.Request);
	Check(Manifest.Id === DatasetId, "Legacy dataset identity mismatch");
	const Tiles = {Elevation: [], LandCover: [], Imagery: []};
	await EachLimited(Object.keys(Packs).sort().flatMap(Path => Packs[Path].Tiles), async Tile => {
		const Grid = Tile.Grid;
		const Geometry = {Column: Tile.Column, Row: Tile.Row, MinX: Grid.MinX, MinZ: Grid.MinZ,
			Spacing: Grid.Spacing, Width: Grid.Width, Height: Grid.Height};
		for (const [Name, Values] of [["Elevation", Grid.Heights], ["LandCover", Grid.Appearance?.Classes], ["Imagery", Grid.Appearance?.Rgb]]) {
			if (!Values) continue;
			const Id = await Content(Coordinator, "world-blobs", {Schema: 1, Kind: Name, ...Geometry, Values});
			Tiles[Name].push({Column: Tile.Column, Row: Tile.Row, Blob: Id});
		}
	});
	const Layers = {};
	for (const [Kind, Entries] of Object.entries(Tiles)) if (Entries.length) {
		Entries.sort((A, B) => A.Row - B.Row || A.Column - B.Column);
		Layers[Kind] = await Content(Coordinator, "world-layers", {Schema: 1, Kind,
			Latitude: Manifest.Latitude, Longitude: Manifest.Longitude,
			VerticalDatum: Kind === "Elevation" ? Manifest.VerticalDatum : undefined,
			Source: Kind === "Elevation" ? Manifest.SourceSha256 : Kind === "LandCover" ? Manifest.Appearance.ClassSha256 : Manifest.Appearance.RgbSha256,
			Tiles: Entries});
	}
	if (Manifest.Water) Layers.Water = await Content(Coordinator, "world-layers", {
		Schema: 1, Kind: "Water", Elevation: Layers.Elevation, Data: Manifest.Water});
	const Climate = Biome(Manifest.Latitude, Manifest.Longitude);
	Layers.Biome = await Content(Coordinator, "world-layers", {Schema: 1, Kind: "Biome", Data: Climate});
	const Region = await Hash(JSON.stringify(ValidateRequest(Manifest.Request)));
	const Document = {Schema: WorldSchema, ReaderVersion: 1, Recipe, Region, BaseDataset: DatasetId,
		Layers, Biome: Climate, FoliageRules: "foliage-v1", Request: Manifest.Request};
	const Revision = await Content(Coordinator, "world-revisions", Document);
	await Coordinator.Storage.put(AdaptationKey, Revision);
	return {Revision, ...Document};
}

export async function WorldRoute(Coordinator, Request) {
	const Path = new URL(Request.url).pathname;
	try {
		if (Path === "/v3/resolve" && Request.method === "POST") {
			const Body = await ReadJson(Request, 2048);
			Check(Body.ReaderVersion === 1 && Object.keys(Body).length === 2, "Unsupported world reader or fields");
			const Region = await Hash(JSON.stringify(ValidateRequest(Body.Request)));
			return Json(await Coordinator.Storage.get(`world-head:${Region}:reader-1:${Recipe}`) ?? {Revision: null});
		}
		if (Path === "/v3/worlds" && Request.method === "POST") {
			const Body = await ReadJson(Request, 1024);
			Check(Body.ReaderVersion === 1 && Object.keys(Body).length === 2, "Unsupported world reader or fields");
			return Json(await StageWorld(Coordinator, Body.DatasetId));
		}
		const Head = /^\/v3\/heads\/([a-f0-9]{64})\/reader-1\/surface-foliage-v1$/.exec(Path);
		if (Head) {
			const Key = "world-head:" + Head[1] + ":reader-1:" + Recipe;
			if (Request.method === "GET") return Json(await Coordinator.Storage.get(Key) ?? {Revision: null});
			if (Request.method === "POST") {
				const Body = await ReadJson(Request, 1024);
				Check(HashPattern.test(Body.Revision) && Object.keys(Body).length === 2
					&& (Body.ExpectedRevision === null || HashPattern.test(Body.ExpectedRevision)), "Invalid promotion request");
				const World = await ObjectJson(Coordinator.Environment, `world-revisions/${Body.Revision}.json`);
				Check(World.Region === Head[1] && World.ReaderVersion === 1 && World.Schema === 1 && World.Recipe === Recipe,
					"Incompatible world revision");
				return Coordinator.Context.blockConcurrencyWhile(async () => {
					const Previous = await Coordinator.Storage.get(Key) ?? {Revision: null};
					if (Previous.Revision !== Body.ExpectedRevision) return Json({Error: "World head changed; reload before promoting"}, 409);
					const Next = {Revision: Body.Revision, PreviousRevision: Previous.Revision};
					await Coordinator.Storage.put(Key, Next);
					return Json(Next);
				});
			}
		}
		const Match = /^\/v3\/(worlds|layers|blobs)\/([a-f0-9]{64})$/.exec(Path);
		if (Match && Request.method === "GET") {
			const Prefix = {worlds: "world-revisions", layers: "world-layers", blobs: "world-blobs"}[Match[1]];
			const Value = await Coordinator.Environment.DATA.get(`${Prefix}/${Match[2]}.json`);
			if (!Value) return Json({Error: "Unknown world object"}, 404);
			return new Response(Value.body, {headers: {"Content-Type": "application/json", "Cache-Control": "private, max-age=31536000, immutable"}});
		}
		return Json({Error: "Unknown world route"}, 404);
	} catch (Error) { return Json({Error: String(Error.message ?? Error).slice(0, 200)}, 400); }
}
