import {ValidateWater} from "./water.js";
import {ValidateAppearance, ValidateAppearanceGrid} from "./appearance.js";

export const Pipeline = "earth-elevation-v2-1";
export const WaterPipeline = "earth-lakes-v1";
export function PipelineFor(Request) {
	return Request.AppearanceMode === "Dual" ? "earth-appearance-v1" : Request.WaterMode === "Lakes" ? WaterPipeline : Pipeline;
}
export const Radii = [2000, 5000, 10000, 20000];
export const HashPattern = /^[a-f0-9]{64}$/;
export const Limits = Object.freeze({Pending: 4, Daily: 8, Total: 32, Attempts: 2, BundleBytes: 16777216});
export function ElevationSpacing(Request) { return Request.ElevationSpacingMeters ?? 120; }

export function Check(Condition, Message) {
	if (!Condition) throw new Error(Message);
}

export function ValidateRequest(Document) {
	Check(Document && typeof Document === "object" && !Array.isArray(Document), "Expected a region request");
	const Fields = ["LatitudeE6", "LongitudeE6", "RadiusMeters", "ElevationProvider"];
	if (Object.hasOwn(Document, "WaterMode")) {
		Check(Document.WaterMode === "Lakes", "Water mode must be Lakes");
		Fields.push("WaterMode");
	}
	if (Object.hasOwn(Document, "ElevationSpacingMeters")) {
		Check([60, 120].includes(Document.ElevationSpacingMeters), "Elevation spacing must be 60 or 120 meters");
		Fields.push("ElevationSpacingMeters");
	}
	if (Object.hasOwn(Document, "AppearanceMode")) {
		Check(Document.AppearanceMode === "Dual", "Appearance mode must be Dual");
		Fields.push("AppearanceMode");
	}
	Check(Object.keys(Document).length === Fields.length && Fields.every(Field => Object.hasOwn(Document, Field)), "Unexpected request fields");
	Check(["LatitudeE6", "LongitudeE6", "RadiusMeters"].every(Field => Number.isSafeInteger(Document[Field])), "Coordinates and radius must be integers");
	Check(Radii.includes(Document.RadiusMeters), "Unsupported radius");
	Check(["Auto", "USGS", "Copernicus"].includes(Document.ElevationProvider), "Unknown elevation provider");
	Check(Math.abs(Document.LatitudeE6) < 75000000 && Math.abs(Document.LongitudeE6) < 180000000, "Unsupported polar or antimeridian region");
	const Extent = Math.ceil(Document.RadiusMeters / 1920) * 1920 + ElevationSpacing(Document) * 1.5;
	const Latitude = Document.LatitudeE6 / 1e6;
	const Longitude = Document.LongitudeE6 / 1e6;
	const DeltaLatitude = Extent / 6378137 * 180 / Math.PI;
	const DeltaLongitude = DeltaLatitude / Math.cos(Latitude * Math.PI / 180);
	Check(Math.abs(Latitude) + DeltaLatitude < 75 && Math.abs(Longitude) + DeltaLongitude < 180, "Region halo crosses projection limits");
	return Object.fromEntries(Fields.filter(Field => Field !== "ElevationSpacingMeters" || Document[Field] !== 120)
		.map(Field => [Field, Document[Field]]));
}

export async function Hash(Text) {
	return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(Text))),
		Value => Value.toString(16).padStart(2, "0")).join("");
}

export function RequestId(Request) {
	return Hash(JSON.stringify({Pipeline: PipelineFor(Request), ...ValidateRequest(Request)}));
}

export function SameRequest(First, Second) {
	return JSON.stringify(ValidateRequest(First)) === JSON.stringify(ValidateRequest(Second));
}

export function Plan(Radius) {
	const Extent = Math.ceil(Radius / 1920);
	const Tiles = [];
	for (let Row = -Extent; Row < Extent; Row++) {
		for (let Column = -Extent; Column < Extent; Column++) {
			const ClosestX = Math.max(Column * 1920, Math.min(0, (Column + 1) * 1920));
			const ClosestZ = Math.max(Row * 1920, Math.min(0, (Row + 1) * 1920));
			if (ClosestX ** 2 + ClosestZ ** 2 <= Radius ** 2) Tiles.push({Column, Row});
		}
	}
	return Tiles;
}

export function ValidateBundle(Bundle, Request) {
	Request = ValidateRequest(Request);
	const Spacing = ElevationSpacing(Request);
	const Segments = 1920 / Spacing;
	const Width = Segments + 3;
	Check(Bundle && typeof Bundle === "object", "Missing processor bundle");
	const Manifest = Bundle.Manifest;
	Check(Manifest && Manifest.Version === 2 && Manifest.Pipeline === PipelineFor(Request), "Unexpected manifest version");
	Check(SameRequest(Manifest.Request, Request), "Manifest belongs to another request");
	Check(HashPattern.test(Manifest.Id) && HashPattern.test(Manifest.SourceSha256) && HashPattern.test(Manifest.SampleSha256), "Invalid source identity");
	Check(Manifest.Latitude === Request.LatitudeE6 / 1e6 && Manifest.Longitude === Request.LongitudeE6 / 1e6, "Geographic origin mismatch");
	Check(Manifest.RadiusMeters === Request.RadiusMeters && Manifest.ChunkSizeMeters === 1920 && Manifest.Spacing === Spacing, "Resolution mismatch");
	Check(["USGS", "Copernicus"].includes(Manifest.Provider)
		&& (Request.ElevationProvider === "Auto" || Request.ElevationProvider === Manifest.Provider), "Unexpected provider fallback");
	for (const Field of ["Name", "Attribution", "Source", "RetrievedUtc", "VerticalDatum", "VerticalNormalization", "SurfaceModel", "FallbackReason"]) {
		Check(typeof Manifest[Field] === "string" && Manifest[Field].length <= 1024, "Missing or oversized provenance");
	}
	Check(Manifest.ElevationUnits === "meters" && Number.isFinite(Manifest.MinElevation) && Number.isFinite(Manifest.MaxElevation)
		&& Manifest.MinElevation > -500 && Manifest.MaxElevation < 9000 && Manifest.MinElevation <= Manifest.MaxElevation, "Invalid manifest elevation");
	const Extent = Math.ceil(Request.RadiusMeters / 1920) * 1920;
	Check(Manifest.MinX === -Extent && Manifest.MinZ === -Extent && Manifest.MaxX === Extent && Manifest.MaxZ === Extent, "Unexpected extent");
	ValidateWater(Manifest);
	ValidateAppearance(Manifest);
	const Tiles = Plan(Request.RadiusMeters);
	const Expected = new Map(Tiles.map(Tile => [`${Tile.Column}:${Tile.Row}`, Tile]));
	const PackPaths = new Set(Tiles.map(Tile => `packs/2/${Math.floor(Tile.Column / 2)}/${Math.floor(Tile.Row / 2)}.json`));
	Check(Manifest.TileCount === Tiles.length && Bundle.Packs && Object.keys(Bundle.Packs).length === PackPaths.size, "Incomplete region");
	const Shared = new Map();
	const SharedAppearance = new Map();
	for (const [Path, Pack] of Object.entries(Bundle.Packs)) {
		Check(PackPaths.has(Path) && Path === `packs/2/${Pack.Column}/${Pack.Row}.json`, "Unexpected pack path");
		Check(Pack.Version === 1 && Pack.Size === 2 && Pack.Id === Manifest.Id && Array.isArray(Pack.Tiles)
			&& Pack.Tiles.length >= 1 && Pack.Tiles.length <= 4, "Invalid pack");
		for (const Tile of Pack.Tiles) {
			const Key = `${Tile.Column}:${Tile.Row}`;
			Check(Expected.delete(Key) && Math.floor(Tile.Column / 2) === Pack.Column && Math.floor(Tile.Row / 2) === Pack.Row, "Duplicate or misplaced tile");
			const Grid = Tile.Grid;
			Check(Grid && Grid.Id === Manifest.Id && Grid.Latitude === Manifest.Latitude && Grid.Longitude === Manifest.Longitude
				&& Grid.Attribution === Manifest.Attribution && Grid.Name === Manifest.Name, "Tile identity mismatch");
			Check(Grid.MinX === Tile.Column * 1920 - Spacing && Grid.MinZ === Tile.Row * 1920 - Spacing
				&& Grid.Spacing === Spacing && Grid.Width === Width && Grid.Height === Width, "Tile halo mismatch");
			Check(Array.isArray(Grid.Heights) && Grid.Heights.length === Width * Width && Grid.Heights.every(Value => Number.isFinite(Value)
				&& Value >= Manifest.MinElevation && Value <= Manifest.MaxElevation), "Invalid tile heights");
			Check(Grid.MinElevation === Math.min(...Grid.Heights) && Grid.MaxElevation === Math.max(...Grid.Heights), "Tile range mismatch");
			ValidateAppearanceGrid(Grid, Request.AppearanceMode === "Dual");
			Grid.Heights.forEach((Height, Index) => {
				const SampleKey = `${Tile.Column * Segments + Index % Width}:${Tile.Row * Segments + Math.floor(Index / Width)}`;
				Check(!Shared.has(SampleKey) || Shared.get(SampleKey) === Height, "Adjacent sampling halos disagree");
				Shared.set(SampleKey, Height);
				if (Grid.Appearance) {
					const Value = `${Grid.Appearance.Classes[Index]}:${Grid.Appearance.Rgb[Index]}`;
					Check(!SharedAppearance.has(SampleKey) || SharedAppearance.get(SampleKey) === Value, "Appearance sampling halos disagree");
					SharedAppearance.set(SampleKey, Value);
				}
			});
		}
	}
	Check(Expected.size === 0, "Missing planned tiles");
	return Bundle;
}

export async function ReadJson(Message, Maximum) {
	const Reader = Message.body?.getReader();
	Check(Reader, "Missing JSON body");
	const Chunks = [];
	let Length = 0;
	try {
		while (true) {
			const {done: Done, value: Value} = await Reader.read();
			if (Done) break;
			Length += Value.byteLength;
			Check(Length <= Maximum, "JSON body exceeds its size limit");
			Chunks.push(Value);
		}
	} catch (Error) {
		await Reader.cancel();
		throw Error;
	}
	const Bytes = new Uint8Array(Length);
	let Offset = 0;
	for (const Chunk of Chunks) { Bytes.set(Chunk, Offset); Offset += Chunk.byteLength; }
	return JSON.parse(new TextDecoder().decode(Bytes));
}

export function Json(Document, Status = 200) {
	return Response.json(Document, {status: Status, headers: {"Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"}});
}
