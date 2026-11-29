import Test from "node:test";
import Assert from "node:assert/strict";
import {ElevationSpacing, Hash, Limits, Pipeline, PipelineFor, Plan, ReadJson, RequestId, ValidateBundle, ValidateRequest} from "../src/contract.js";
import {JobCoordinator, Deliver} from "../src/jobs.js";
import {Handle} from "../src/handler.js";
import {Biome, StageWorld, WorldRoute} from "../src/worlds.js";

Test("world revisions adapt existing snapshots, reuse unchanged layer blobs, and promote with conflict checks", async () => {
	const Control = Harness();
	const RegionRequest = {...Region, LatitudeE6: 46498000, LongitudeE6: 7727000, WaterMode: "Lakes", AppearanceMode: "Dual", ElevationSpacingMeters: 60};
	const Job = await (await Control.Jobs.Fetch(Create(RegionRequest))).json();
	await Control.Jobs.Alarm();
	const Ready = await Control.Context.storage.get("job:" + Job.Id);
	const World = await StageWorld(Control.Jobs, Ready.ManifestId);
	Assert.equal(World.Schema, 1);
	Assert.equal(World.Biome.Tree, "Pine");
	Assert.equal(Control.Computations, 1);
	const Writes = Control.Writes.length;
	Assert.deepEqual(await StageWorld(Control.Jobs, Ready.ManifestId), World);
	Assert.equal(Control.Writes.length, Writes);
	for (const Layer of Object.values(World.Layers)) Assert.ok(Control.Stored.has(`world-layers/${Layer}.json`));
	const Path = `https://terrain.test/v3/heads/${World.Region}/reader-1/surface-foliage-v1`;
	const Promote = ExpectedRevision => new Request(Path, {method: "POST", body: JSON.stringify({Revision: World.Revision, ExpectedRevision})});
	const FirstPromotion = await WorldRoute(Control.Jobs, Promote(null));
	Assert.equal(FirstPromotion.status, 200, await FirstPromotion.text());
	Assert.equal((await WorldRoute(Control.Jobs, Promote(null))).status, 409);
	Assert.equal((await WorldRoute(Control.Jobs, Promote(World.Revision))).status, 200);
	Assert.equal((await (await WorldRoute(Control.Jobs, new Request(Path))).json()).Revision, World.Revision);
	const Resolve = await Handle(new Request("https://terrain.test/v3/resolve", {method: "POST", headers: {Authorization: "Bearer " + ApiKey},
		body: JSON.stringify({Request: RegionRequest, ReaderVersion: 1})}), Control.Environment);
	Assert.equal((await Resolve.json()).Revision, World.Revision);
	const OperatorRequest = new Request(Path, {method: "POST", headers: {Authorization: "Bearer " + ApiKey}, body: JSON.stringify({Revision: World.Revision, ExpectedRevision: World.Revision})});
	Assert.equal((await Handle(OperatorRequest.clone(), Control.Environment)).status, 503);
	Control.Environment.WORLD_ADMIN_KEY = "operator-only-secret-" + "x".repeat(32);
	Assert.equal((await Handle(OperatorRequest.clone(), Control.Environment)).status, 401);
	const Response = await Handle(new Request("https://terrain.test/v3/worlds/" + World.Revision, {headers: {Authorization: "Bearer " + ApiKey}}), Control.Environment);
	Assert.equal(Response.status, 200);
	Assert.equal((await Response.json()).BaseDataset, Ready.ManifestId);
	Assert.equal((await Handle(new Request("https://terrain.test/v3/worlds/" + World.Revision), Control.Environment)).status, 401);
	const Changed = Bundle(RegionRequest);
	Changed.Manifest.Id = "9".repeat(64);
	Changed.Manifest.Appearance.RetrievedUtc = "New provenance";
	for (const Pack of Object.values(Changed.Packs)) {
		Pack.Id = Changed.Manifest.Id;
		for (const Tile of Pack.Tiles) Tile.Grid.Id = Changed.Manifest.Id;
	}
	for (const [Path, Pack] of Object.entries(Changed.Packs)) await Control.Jobs.PutImmutable(`datasets/${Changed.Manifest.Id}/${Path}`, Pack);
	await Control.Jobs.PutImmutable(`datasets/${Changed.Manifest.Id}/manifest.json`, Changed.Manifest);
	const Next = await StageWorld(Control.Jobs, Changed.Manifest.Id);
	Assert.notEqual(Next.Revision, World.Revision);
	Assert.deepEqual(Next.Layers, World.Layers);
	const Upgrade = new Request(Path, {method: "POST", body: JSON.stringify({Revision: Next.Revision, ExpectedRevision: World.Revision})});
	Assert.equal((await WorldRoute(Control.Jobs, Upgrade)).status, 200);
	Assert.equal((await WorldRoute(Control.Jobs, Promote(Next.Revision))).status, 200);
	Assert.ok(Control.Stored.has(`datasets/${Ready.ManifestId}/manifest.json`));
});

Test("biome fallback does not invent desert cactuses outside curated regions", () => {
	Assert.equal(Biome(46.498, 7.727).Tree, "Pine");
	Assert.equal(Biome(46.8523, -121.7603).Tree, "Pine");
	Assert.equal(Biome(33, -112).Cactus, true);
	Assert.equal(Biome(25, 15).Cactus, undefined);
});

Test("interrupted world adaptation does not publish a revision or refresh sources and resumes safely", async () => {
	const Control = Harness();
	const Job = await (await Control.Jobs.Fetch(Create())).json();
	await Control.Jobs.Alarm();
	const Ready = await Control.Context.storage.get("job:" + Job.Id);
	Control.FailPath = Path => Path.startsWith("world-revisions/");
	await Assert.rejects(StageWorld(Control.Jobs, Ready.ManifestId), /Simulated R2 interruption/);
	Assert.equal(Control.Computations, 1);
	Assert.equal([...Control.Stored.keys()].filter(Key => Key.startsWith("world-revisions/")).length, 0);
	const World = await StageWorld(Control.Jobs, Ready.ManifestId);
	Assert.ok(Control.Stored.has(`world-revisions/${World.Revision}.json`));
	Assert.equal(Control.Computations, 1);
	const InvalidReader = new Request("https://terrain.test/v3/worlds", {method: "POST", body: JSON.stringify({DatasetId: Ready.ManifestId, ReaderVersion: 2})});
	Assert.equal((await WorldRoute(Control.Jobs, InvalidReader)).status, 400);
});

const Region = {LatitudeE6: 46852300, LongitudeE6: -121760300, RadiusMeters: 2000, ElevationProvider: "Auto"};
const ApiKey = "local-unit-test-key-not-a-production-secret";

function Bundle(Request = Region) {
	Request = ValidateRequest(Request);
	const Spacing = ElevationSpacing(Request);
	const Width = 1920 / Spacing + 3;
	const Extent = Math.ceil(Request.RadiusMeters / 1920) * 1920;
	const Tiles = Plan(Request.RadiusMeters);
	const Manifest = {
		Version: 2, Pipeline: PipelineFor(Request), Request, Id: (Request.AppearanceMode === "Dual" ? "d" : Spacing === 60 ? "f" : "a").repeat(64), SourceSha256: "b".repeat(64), SampleSha256: "c".repeat(64),
		Latitude: Request.LatitudeE6 / 1e6, Longitude: Request.LongitudeE6 / 1e6, RadiusMeters: Request.RadiusMeters,
		ChunkSizeMeters: 1920, Spacing, MinX: -Extent, MinZ: -Extent, MaxX: Extent, MaxZ: Extent,
		MinElevation: 4000, MaxElevation: 4000, TileCount: Tiles.length, Name: "Synthetic test only", Attribution: "Test",
		Provider: Request.ElevationProvider === "Copernicus" ? "Copernicus" : "USGS", Source: "Test", RetrievedUtc: "Test",
		VerticalDatum: "Test", VerticalNormalization: "None", SurfaceModel: "Test", FallbackReason: "", ElevationUnits: "meters",
	};
	if (Request.WaterMode === "Lakes") Manifest.Water = {
		Version: 1, Mode: "Lakes", Provider: "OpenStreetMap", Source: "Test", RetrievedUtc: "Test", Attribution: "Test",
		SourceSha256: "d".repeat(64), GeometrySha256: "e".repeat(64), VerticalDatum: "Test", HeightMethod: "Test",
		Bodies: [{Id: "way/1", Height: 4000, SampleCount: 1, HeightSpreadMeters: 0, Triangles: [[0, 0, 100, 0, 0, 100]]}], Skipped: [],
	};
	if (Request.AppearanceMode === "Dual") Manifest.Appearance = {
		Version: 1, Mode: "Dual", LandCover: "ESA WorldCover 2021 v200", Imagery: "ESA WorldCover Sentinel-2 2021 RGBNIR v200",
		Attribution: "Test", ColorTransform: "Test", Sampling: "Test", MissingPolicy: "Test", RetrievedUtc: "Test",
		ClassSha256: "d".repeat(64), RgbSha256: "e".repeat(64), SampleCount: (Extent * 2 / Spacing + 3) ** 2,
		LandCoverValidSamples: (Extent * 2 / Spacing + 3) ** 2, ImageryValidSamples: (Extent * 2 / Spacing + 3) ** 2,
		PreparationMilliseconds: 10, Sources: ["https://esa-worldcover.s3.eu-central-1.amazonaws.com/test.tif",
			"https://esa-worldcover-s2.s3.eu-central-1.amazonaws.com/test.tif"],
	};
	const Packs = {};
	for (const {Column, Row} of Tiles) {
		const PackColumn = Math.floor(Column / 2);
		const PackRow = Math.floor(Row / 2);
		const Path = `packs/2/${PackColumn}/${PackRow}.json`;
		const Pack = Packs[Path] ??= {Version: 1, Id: Manifest.Id, Size: 2, Column: PackColumn, Row: PackRow, Tiles: []};
		Pack.Tiles.push({Column, Row, Grid: {
			Id: Manifest.Id, Latitude: Manifest.Latitude, Longitude: Manifest.Longitude, Name: Manifest.Name, Attribution: Manifest.Attribution,
			MinX: Column * 1920 - Spacing, MinZ: Row * 1920 - Spacing, Spacing, Width, Height: Width,
			MinElevation: 4000, MaxElevation: 4000, Heights: Array(Width * Width).fill(4000),
		}});
		if (Manifest.Appearance) Pack.Tiles.at(-1).Grid.Appearance = {
			Classes: Array(Width * Width).fill(60), Rgb: Array(Width * Width).fill(0xAA4433),
		};
	}
	return {Manifest, Packs};
}

class Storage {
	Values = new Map();
	Alarm = null;
	async get(Key) { return structuredClone(this.Values.get(Key)); }
	async put(Key, Value) { this.Values.set(Key, structuredClone(Value)); }
	async list({prefix: Prefix}) { return new Map([...this.Values].filter(([Key]) => Key.startsWith(Prefix)).map(([Key, Value]) => [Key, structuredClone(Value)])); }
	async getAlarm() { return this.Alarm; }
	async setAlarm(Time) { this.Alarm = Time; }
	async deleteAlarm() { this.Alarm = null; }
	async transaction(Callback) { return Callback(this); }
}

Test("20 km full snapshot fits pack/bundle budgets and stages all versioned layers", async () => {
	const Request = {...Region, RadiusMeters: 20000, AppearanceMode: "Dual", WaterMode: "Lakes", ElevationSpacingMeters: 60};
	const Value = Bundle(Request);
	ValidateBundle(Value, Request);
	Assert.equal(Value.Manifest.TileCount, 384);
	Value.Manifest.Water.Bodies[0].SampleCount = 20000;
	ValidateBundle(Value, Request);
	Value.Manifest.Water.Bodies[0].SampleCount = 500000;
	Assert.throws(() => ValidateBundle(Value, Request), /height provenance/);
	Value.Manifest.Water.Bodies[0].SampleCount = 20000;
	Assert.ok(Buffer.byteLength(JSON.stringify(Value)) < Limits.BundleBytes);
	for (const Pack of Object.values(Value.Packs)) Assert.ok(Buffer.byteLength(JSON.stringify(Pack)) < 1048576);
	const Control = Harness();
	const Job = await (await Handle(Create(Request), Control.Environment)).json();
	await Control.Jobs.Alarm();
	const Ready = await (await Handle(Create(Request), Control.Environment)).json();
	Assert.equal(Ready.State, "Ready");
	const World = await StageWorld(Control.Jobs, Ready.ManifestId);
	Assert.equal(World.Request.RadiusMeters, 20000);
	Assert.deepEqual(Object.keys(World.Layers).sort(), ["Biome", "Elevation", "Imagery", "LandCover", "Water"]);
	for (const Kind of ["Elevation", "LandCover", "Imagery"]) {
		const Layer = JSON.parse(Control.Stored.get(`world-layers/${World.Layers[Kind]}.json`).Payload);
		Assert.equal(Layer.Tiles.length, 384);
	}
	Assert.equal(Control.Computations, 1);
	Assert.deepEqual(await StageWorld(Control.Jobs, Ready.ManifestId), World);
});

Test("processor status authenticates, uses a real Request and does not admit a terrain job", async () => {
	const Control = Harness();
	Control.ProcessorResponse = () => Response.json({ContractVersion: 2, FullFeatureRadii: [2000, 5000, 10000, 20000]});
	const Status = await Handle(new Request("https://terrain.test/v2/processor-status", {headers: {Authorization: "Bearer " + ApiKey}}), Control.Environment);
	Assert.equal(Status.status, 200);
	Assert.equal((await Status.json()).ContractVersion, 2);
	Assert.equal(Control.Context.storage.Values.size, 0);
	Assert.equal((await Handle(new Request("https://terrain.test/v2/processor-status"), Control.Environment)).status, 401);
});

function Harness() {
	const Stored = new Map();
	const Writes = [];
	let Gate = Promise.resolve();
	const Context = {storage: new Storage(), blockConcurrencyWhile(Callback) {
		const Result = Gate.then(Callback);
		Gate = Result.catch(() => {});
		return Result;
	}};
	const Control = {Computations: 0, FailPath: null, SourceFailure: false, ProcessorResponse: null, Stored, Writes, Context};
	const Environment = {TERRAIN_API_KEY: ApiKey, DATA: {
		async head(Key) { return Stored.has(Key) ? {customMetadata: Stored.get(Key).Metadata} : null; },
		async get(Key) {
			const Value = Stored.get(Key);
			return Value ? {body: new Response(Value.Payload).body, httpEtag: '"test"'} : null;
		},
		async put(Key, Payload, Options) {
			if (Control.FailPath?.(Key)) { Control.FailPath = null; throw new Error("Simulated R2 interruption"); }
			Stored.set(Key, {Payload, Metadata: Options.customMetadata});
			Writes.push(Key);
		},
	}, PROCESSOR: {getByName() { return {async fetch(Request) {
		Control.Computations += 1;
		if (Control.ProcessorResponse) return Control.ProcessorResponse();
		if (Control.SourceFailure) return Response.json({Error: "Source missing"}, {status: 422});
		return Response.json(Bundle(await Request.json()));
	}}; }}};
	Control.Jobs = new JobCoordinator(Context, Environment);
	Environment.JOBS = {getByName() { return {fetch: Request => Control.Jobs.Fetch(Request)}; }};
	Control.Environment = Environment;
	return Control;
}

function Create(Body = Region, Headers = {Authorization: "Bearer " + ApiKey}) {
	return new Request("https://terrain.test/v2/regions", {method: "POST", headers: Headers, body: JSON.stringify(Body)});
}

Test("dual channels isolate cache identity and validate provenance, coverage, arrays and halos", async () => {
	for (const Spacing of [60, 120]) for (const Wet of [false, true]) {
		const Legacy = ValidateRequest({...Region, ElevationSpacingMeters: Spacing, ...(Wet ? {WaterMode: "Lakes"} : {})});
		const Request = {...Legacy, AppearanceMode: "Dual"};
		Assert.equal(PipelineFor(Request), "earth-appearance-v1");
		Assert.notEqual(await RequestId(Request), await RequestId(Legacy));
		Assert.equal(await RequestId(Request), await RequestId(Object.fromEntries(Object.entries(Request).reverse())));
		ValidateBundle(Bundle(Request), Request);
		for (const Corrupt of [
			Value => { delete Value.Manifest.Appearance; },
			Value => { Value.Manifest.Appearance.LandCover = "Unknown"; },
			Value => { Value.Manifest.Appearance.RgbSha256 = "bad"; },
			Value => { Value.Manifest.Appearance.SampleCount = 1; },
			Value => { Value.Manifest.Appearance.ImageryValidSamples = 0; },
			Value => { Value.Manifest.Appearance.PreparationMilliseconds = Infinity; },
			Value => { Value.Manifest.Appearance.Sources[0] = "https://other.test/file.tif"; },
			Value => { delete Object.values(Value.Packs)[0].Tiles[0].Grid.Appearance; },
			Value => { Object.values(Value.Packs)[0].Tiles[0].Grid.Appearance.Classes[0] = 42; },
			Value => { Object.values(Value.Packs)[0].Tiles[0].Grid.Appearance.Rgb.pop(); },
			Value => { Object.values(Value.Packs)[0].Tiles[0].Grid.Appearance.Rgb[0] = -2; },
			Value => { Object.values(Value.Packs)[0].Tiles[0].Grid.Appearance.Rgb[0] = 16777216; },
			Value => { Object.values(Value.Packs)[0].Tiles[0].Grid.Appearance.Rgb[0] = 1.5; },
			Value => { Object.values(Value.Packs)[0].Tiles[0].Grid.Appearance.Rgb.fill(0); },
			Value => { Object.values(Value.Packs)[0].Tiles[0].Grid.Appearance.Classes.fill(30); },
		]) {
			const Value = Bundle(Request);
			Corrupt(Value);
			Assert.throws(() => ValidateBundle(Value, Request));
		}
		const Unexpected = Bundle(Legacy);
		Unexpected.Manifest.Appearance = Bundle(Request).Manifest.Appearance;
		Assert.throws(() => ValidateBundle(Unexpected, Legacy));
		delete Unexpected.Manifest.Appearance;
		Object.values(Unexpected.Packs)[0].Tiles[0].Grid.Appearance = {Classes: [], Rgb: []};
		Assert.throws(() => ValidateBundle(Unexpected, Legacy));
	}
	for (const Change of [{AppearanceMode: "Legacy"}, {AppearanceMode: true}, {AppearanceMode: "Dual", RadiusMeters: 3000}]) {
		Assert.throws(() => ValidateRequest({...Region, ...Change}));
	}
});

Test("coordinate validation, canonical job identity and all four plans", async () => {
	for (const [Radius, Count] of [[2000, 12], [5000, 32], [10000, 112], [20000, 384]]) {
		Assert.equal(Plan(Radius).length, Count);
		ValidateBundle(Bundle({...Region, RadiusMeters: Radius}), {...Region, RadiusMeters: Radius});
	}
	Assert.equal(await RequestId(Region), await RequestId(Object.fromEntries(Object.entries(Region).reverse())));
	Assert.notEqual(await RequestId(Region), await RequestId({...Region, LatitudeE6: Region.LatitudeE6 + 1}));
	Assert.notEqual(await RequestId(Region), await RequestId({...Region, ElevationProvider: "USGS"}));
	for (const Change of [{LatitudeE6: NaN}, {LongitudeE6: 179999999}, {LatitudeE6: 74999999}, {RadiusMeters: 1},
		{LatitudeE6: 1.5}, {ElevationProvider: "Unknown"}, {Url: "http://internal"}]) {
		Assert.throws(() => ValidateRequest({...Region, ...Change}));
	}
});

Test("lake requests isolate cache keys without changing existing elevation identities", async () => {
	const Wet = {...Region, WaterMode: "Lakes"};
	Assert.equal(await RequestId(Region), await Hash(JSON.stringify({Pipeline, ...Region})));
	Assert.notEqual(await RequestId(Wet), await RequestId(Region));
	Assert.deepEqual(ValidateRequest(Wet), Wet);
	for (const Change of [{WaterMode: "None"}, {WaterMode: "Oceans"}, {RadiusMeters: 3000}]) {
		Assert.throws(() => ValidateRequest({...Wet, ...Change}));
	}
	ValidateBundle(Bundle(Wet), Wet);
	for (const Corrupt of [
		Value => { delete Value.Manifest.Water; },
		Value => { Value.Manifest.Water.VerticalDatum = "other"; },
		Value => { Value.Manifest.Water.Bodies[0].Height = 9001; },
		Value => { Value.Manifest.Water.Bodies[0].Triangles[0][2] = -100; },
		Value => { Value.Manifest.Water.Bodies[0].Triangles = Array(513).fill([0, 0, 100, 0, 0, 100]); },
		Value => { Value.Manifest.Pipeline = Pipeline; },
	]) {
		const Value = Bundle(Wet);
		Corrupt(Value);
		Assert.throws(() => ValidateBundle(Value, Wet));
	}
	const Unexpected = Bundle();
	Unexpected.Manifest.Water = Bundle(Wet).Manifest.Water;
	Assert.throws(() => ValidateBundle(Unexpected, Region));
});

Test("resolution preserves legacy keys, isolates fine data and rejects unsupported requests", async () => {
	for (const Base of [Region, {...Region, WaterMode: "Lakes"}]) {
		Assert.equal(await RequestId(Base), await Hash(JSON.stringify({Pipeline: PipelineFor(Base), ...Base})));
		Assert.equal(await RequestId(Base), await RequestId({...Base, ElevationSpacingMeters: 120}));
		Assert.deepEqual(ValidateRequest({...Base, ElevationSpacingMeters: 120}), Base);
		Assert.notEqual(await RequestId(Base), await RequestId({...Base, ElevationSpacingMeters: 60}));
		ValidateBundle(Bundle({...Base, ElevationSpacingMeters: 60}), {...Base, ElevationSpacingMeters: 60});
	}
	for (const Spacing of [30, 90, 240, 0, -60, 60.1, "60", null, true]) {
		Assert.throws(() => ValidateRequest({...Region, ElevationSpacingMeters: Spacing}));
	}
});

Test("fine packs validate all radii, payload budgets and shared halos", () => {
	for (const RadiusMeters of [2000, 5000, 10000, 20000]) {
		const Request = {...Region, RadiusMeters, ElevationSpacingMeters: 60};
		const Value = Bundle(Request);
		ValidateBundle(Value, Request);
		Assert.ok(Buffer.byteLength(JSON.stringify(Value)) < Limits.BundleBytes);
		for (const Pack of Object.values(Value.Packs)) Assert.ok(Buffer.byteLength(JSON.stringify(Pack)) < 1048576);
	}
	const Request = {...Region, ElevationSpacingMeters: 60};
	for (const Corrupt of [
		Value => { Value.Manifest.Spacing = 120; },
		Value => { delete Value.Manifest.Request.ElevationSpacingMeters; },
		Value => { Object.values(Value.Packs)[0].Tiles[0].Grid.Width = 19; },
		Value => { Object.values(Value.Packs)[0].Tiles[0].Grid.MinX -= 60; },
		Value => {
			Value.Manifest.MinElevation = 3999;
			const Grid = Object.values(Value.Packs)[0].Tiles[0].Grid;
			Grid.MinElevation = 3999;
			Grid.Heights[1224] = 3999;
		},
	]) {
		const Value = Bundle(Request);
		Corrupt(Value);
		Assert.throws(() => ValidateBundle(Value, Request));
	}
	Assert.throws(() => ValidateBundle(Bundle(), Request));
	Assert.throws(() => ValidateBundle(Bundle(Request), Region));
});

Test("fine jobs publish separately while default resolution aliases reuse quota and snapshots", async () => {
	const Control = Harness();
	const Fine = {...Region, ElevationSpacingMeters: 60};
	await Handle(Create(), Control.Environment);
	await Control.Jobs.Alarm();
	const Original = await (await Handle(Create(), Control.Environment)).json();
	const Alias = await (await Handle(Create({...Region, ElevationSpacingMeters: 120}), Control.Environment)).json();
	Assert.equal(Alias.Id, Original.Id);
	Assert.equal(Alias.ManifestId, Original.ManifestId);
	Assert.equal(Control.Context.storage.Values.get("usage").Count, 1);
	await Handle(Create(Fine), Control.Environment);
	await Control.Jobs.Alarm();
	const Ready = await (await Handle(Create(Fine), Control.Environment)).json();
	const Warm = await (await Handle(Create(Fine), Control.Environment)).json();
	Assert.equal(Ready.State, "Ready");
	Assert.equal(Warm.ManifestId, Ready.ManifestId);
	Assert.notEqual(Ready.Id, Original.Id);
	Assert.notEqual(Ready.ManifestId, Original.ManifestId);
	Assert.equal(Control.Computations, 2);
	Assert.equal(Control.Context.storage.Values.get("usage").Count, 2);
	Assert.match(Control.Writes.at(-1), /manifest.json$/);
});

Test("lake manifest publishes atomically and warm water requests reuse the same snapshot", async () => {
	const Control = Harness();
	const Wet = {...Region, WaterMode: "Lakes"};
	await Handle(Create(Wet), Control.Environment);
	await Control.Jobs.Alarm();
	const First = await (await Handle(Create(Wet), Control.Environment)).json();
	const Second = await (await Handle(Create(Wet), Control.Environment)).json();
	Assert.equal(First.State, "Ready");
	Assert.equal(Second.ManifestId, First.ManifestId);
	Assert.equal(Control.Computations, 1);
	Assert.match(Control.Writes.at(-1), /manifest.json$/);
	const Response = await Deliver("/v2/datasets/" + First.ManifestId + "/manifest.json", Control.Environment);
	Assert.equal((await Response.json()).Water.Bodies.length, 1);
});

Test("dual-channel packs publish last, reuse warm jobs, and leave legacy snapshots untouched", async () => {
	const Control = Harness();
	const Request = {...Region, WaterMode: "Lakes", ElevationSpacingMeters: 60, AppearanceMode: "Dual"};
	await Handle(Create(), Control.Environment);
	await Control.Jobs.Alarm();
	const Legacy = await (await Handle(Create(), Control.Environment)).json();
	await Handle(Create(Request), Control.Environment);
	await Control.Jobs.Alarm();
	const First = await (await Handle(Create(Request), Control.Environment)).json();
	const Second = await (await Handle(Create(Request), Control.Environment)).json();
	Assert.equal(First.State, "Ready");
	Assert.equal(Second.ManifestId, First.ManifestId);
	Assert.notEqual(First.ManifestId, Legacy.ManifestId);
	Assert.equal(Control.Computations, 2);
	Assert.equal(Control.Context.storage.Values.get("usage").Count, 2);
	Assert.match(Control.Writes.at(-1), /manifest.json$/);
	const Snapshot = await (await Deliver("/v2/datasets/" + First.ManifestId + "/manifest.json", Control.Environment)).json();
	Assert.equal(Snapshot.Appearance.Mode, "Dual");
	Assert.equal(Snapshot.Water.Bodies.length, 1);
	Assert.equal((await (await Handle(Create(), Control.Environment)).json()).ManifestId, Legacy.ManifestId);
});

Test("atomic bundle validation rejects wrong identity, missing tiles, holes and seam disagreements", () => {
	const Corruptions = [
		Value => { Value.Manifest.Request = {...Region, LongitudeE6: 0}; },
		Value => { Value.Manifest.Provider = "Unknown"; },
		Value => { delete Value.Packs[Object.keys(Value.Packs)[0]]; },
		Value => { Object.values(Value.Packs)[0].Tiles.pop(); },
		Value => { Object.values(Value.Packs)[0].Tiles[0].Grid.Heights[0] = null; },
		Value => { Object.values(Value.Packs)[0].Tiles[0].Grid.MinX += 120; },
		Value => {
			Value.Manifest.MinElevation = 3999;
			const Grid = Object.values(Value.Packs)[0].Tiles[0].Grid;
			Grid.MinElevation = 3999;
			Grid.Heights[360] = 3999;
		},
	];
	for (const Corrupt of Corruptions) {
		const Value = Bundle();
		Corrupt(Value);
		Assert.throws(() => ValidateBundle(Value, Region));
	}
	Assert.throws(() => ValidateBundle(Bundle(), {...Region, ElevationProvider: "Copernicus"}));
});

Test("matching clients share a durable job, publish last, and reuse the warm snapshot", async () => {
	const Control = Harness();
	const Responses = await Promise.all(Array.from({length: 12}, () => Handle(Create(), Control.Environment)));
	const Jobs = await Promise.all(Responses.map(Response => Response.json()));
	Assert.ok(Jobs.every(Job => Job.Id === Jobs[0].Id));
	Assert.equal(Control.Context.storage.Values.size, 2);
	Assert.equal(Control.Computations, 0);
	Control.Jobs = new JobCoordinator(Control.Context, Control.Environment);
	await Control.Jobs.Alarm();
	const Ready = await (await Handle(Create(), Control.Environment)).json();
	Assert.equal(Ready.State, "Ready");
	Assert.equal(Control.Computations, 1);
	Assert.match(Control.Writes.at(-1), /manifest.json$/);
	Assert.equal(Control.Context.storage.Alarm, null);
	await Control.Jobs.Alarm();
	Assert.equal(Control.Computations, 1);
});

Test("interrupted publication stays private and resumes without recomputing elevation", async () => {
	const Control = Harness();
	await Handle(Create(), Control.Environment);
	Control.FailPath = Path => Path.includes("packs/");
	await Control.Jobs.Alarm();
	Assert.equal((await Deliver("/v2/datasets/" + "a".repeat(64) + "/manifest.json", Control.Environment)).status, 404);
	Control.Jobs = new JobCoordinator(Control.Context, Control.Environment);
	await Control.Jobs.Alarm();
	Assert.equal(Control.Computations, 1);
	Assert.equal((await (await Handle(Create(), Control.Environment)).json()).State, "Ready");
	Assert.equal((await Deliver("/v2/datasets/" + "a".repeat(64) + "/manifest.json", Control.Environment)).status, 200);
	await Assert.rejects(Control.Jobs.PutImmutable(Control.Writes.at(-1), {Corrupt: true}));
});

Test("authentication, payload limits, private routes and read-only HEAD", async () => {
	const Control = Harness();
	Assert.equal((await Handle(Create(Region, {}), Control.Environment)).status, 401);
	Assert.equal(Control.Context.storage.Values.size, 0);
	Assert.equal((await Handle(Create({...Region, Url: "http://internal"}), Control.Environment)).status, 400);
	await Assert.rejects(ReadJson(new Response("x".repeat(1025)), 1024));
	await Handle(Create(), Control.Environment);
	await Control.Jobs.Alarm();
	const Before = Control.Writes.length;
	const HeadResponse = await Handle(new Request("https://terrain.test/v2/datasets/" + "a".repeat(64) + "/manifest.json",
		{method: "HEAD", headers: {Authorization: "Bearer " + ApiKey}}), Control.Environment);
	Assert.equal(HeadResponse.status, 200);
	Assert.equal(await HeadResponse.text(), "");
	Assert.equal(Control.Writes.length, Before);
	for (const Path of ["/staging/test.json", "/.env", "/v2/datasets/test/manifest.json", "/?url=http://internal"]) {
		Assert.equal((await Handle(new Request("https://terrain.test" + Path, {headers: {Authorization: "Bearer " + ApiKey}}), Control.Environment)).status, 404);
	}
});

Test("source failure is terminal; pending, daily and total admission limits are bounded", async () => {
	const Control = Harness();
	Control.SourceFailure = true;
	for (let Index = 0; Index < Limits.Pending; Index++) {
		Assert.equal((await Handle(Create({...Region, LongitudeE6: Region.LongitudeE6 + Index}), Control.Environment)).status, 202);
	}
	Assert.equal((await Handle(Create({...Region, LongitudeE6: 0}), Control.Environment)).status, 429);
	for (let Index = 0; Index < Limits.Pending; Index++) await Control.Jobs.Alarm();
	const Failed = await (await Handle(Create(), Control.Environment)).json();
	Assert.equal(Failed.State, "Failed");
	Assert.equal(Failed.Error, "Processor HTTP 422: Source missing");
	Assert.equal(Control.Computations, Limits.Pending);
	await Control.Context.storage.put("usage", {Day: new Date().toISOString().slice(0, 10), Count: Limits.Daily});
	Assert.equal((await Handle(Create({...Region, LongitudeE6: 0}), Control.Environment)).status, 429);
	await Control.Context.storage.put("usage", {Day: "yesterday", Count: Limits.Daily});
	for (let Index = Limits.Pending; Index < Limits.Total; Index++) {
		await Control.Context.storage.put("job:" + await Hash(String(Index)), {State: "Failed"});
	}
	Assert.equal((await Handle(Create({...Region, LongitudeE6: 0}), Control.Environment)).status, 429);
});

Test("operator retries are explicit, quota charged, and cannot refresh a ready snapshot", async () => {
	const Control = Harness();
	Control.SourceFailure = true;
	const Job = await (await Handle(Create(), Control.Environment)).json();
	await Control.Jobs.Alarm();
	const Retry = () => new Request(`https://terrain.test/v2/jobs/${Job.Id}/retry`, {
		method: "POST", headers: {Authorization: "Bearer " + ApiKey}, body: "{}",
	});
	Control.SourceFailure = false;
	Assert.equal((await Handle(Retry(), Control.Environment)).status, 202);
	Assert.equal((await Control.Context.storage.get("usage")).Count, 2);
	await Control.Jobs.Alarm();
	Assert.equal((await Handle(Retry(), Control.Environment)).status, 409);
	Assert.equal(Control.Computations, 2);
});

Test("processor HTTP diagnostics survive retries without publishing partial data or silently restarting failed jobs", async Context => {
	const Logs = Context.mock.method(console, "error", () => {});
	const Control = Harness();
	Control.ProcessorResponse = () => new Response("There is no Container instance available at this time.", {status: 503});
	const Job = await (await Handle(Create({...Region, WaterMode: "Lakes"}), Control.Environment)).json();
	await Control.Jobs.Alarm();
	Assert.equal((await Control.Context.storage.get("job:" + Job.Id)).State, "Queued");
	await Control.Jobs.Alarm();
	const Failed = await (await Handle(Create({...Region, WaterMode: "Lakes"}), Control.Environment)).json();
	Assert.equal(Failed.State, "Failed");
	Assert.equal(Failed.Error, "Processor HTTP 503: There is no Container instance available at this time.");
	Assert.equal(Control.Computations, 2);
	Assert.equal(Control.Stored.size, 0);
	Assert.equal((await Control.Context.storage.get("usage")).Count, 1);
	Assert.equal(Logs.mock.calls.length, 2);
	Assert.equal(Logs.mock.calls[1].arguments[1].JobId, Job.Id);
	Assert.equal(Logs.mock.calls[1].arguments[1].Error, Failed.Error);
});

Test("restart after the commit marker recovers Ready even at the retry limit", async () => {
	const Control = Harness();
	const Job = await (await Handle(Create(), Control.Environment)).json();
	await Control.Jobs.Alarm();
	const Stored = await Control.Context.storage.get("job:" + Job.Id);
	await Control.Context.storage.put("job:" + Job.Id, {...Stored, State: "Preparing", Attempt: Limits.Attempts, ManifestId: null});
	Control.Jobs = new JobCoordinator(Control.Context, Control.Environment);
	await Control.Jobs.Alarm();
	Assert.equal((await (await Handle(Create(), Control.Environment)).json()).State, "Ready");
	Assert.equal(Control.Computations, 1);
});
