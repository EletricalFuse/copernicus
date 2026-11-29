import {Check, Hash, HashPattern, Json, Limits, ReadJson, RequestId, ValidateBundle, ValidateRequest} from "./contract.js";
import {ProcessorFailure} from "./processor-response.js";
import {WorldRoute} from "./worlds.js";

function PublicJob(Job) {
	return {Id: Job.Id, State: Job.State, Request: Job.Request, ManifestId: Job.ManifestId ?? null,
		Error: Job.Error ?? "", Attempt: Job.Attempt, RetryAfterSeconds: 3};
}

export class JobCoordinator {
	constructor(Context, Environment) {
		this.Context = Context;
		this.Storage = Context.storage;
		this.Environment = Environment;
	}

	async Fetch(Request) {
		const Path = new URL(Request.url).pathname;
		if (Path.startsWith("/v3/")) return WorldRoute(this, Request);
		if (Request.method === "GET" && /^\/v2\/jobs\/[a-f0-9]{64}$/.test(Path)) {
			const Job = await this.Storage.get("job:" + Path.split("/").pop());
			return Job ? Json(PublicJob(Job)) : Json({Error: "Unknown job"}, 404);
		}
		const Retry = /^\/v2\/jobs\/([a-f0-9]{64})\/retry$/.exec(Path);
		if (Request.method !== "POST" || (Path !== "/v2/regions" && !Retry)) return Json({Error: "Unknown job route"}, 404);
		let Region;
		try {
			const Document = await ReadJson(Request, 1024);
			if (Retry) Check(Document && typeof Document === "object" && !Array.isArray(Document)
				&& Object.keys(Document).length === 0, "Retry body must be an empty object");
			Region = Retry ? null : ValidateRequest(Document);
		} catch (Error) {
			return Json({Error: String(Error.message ?? Error).slice(0, 200)}, 400);
		}
		const Id = Retry ? Retry[1] : await RequestId(Region);
		return this.Context.blockConcurrencyWhile(async () => {
			const Existing = await this.Storage.get("job:" + Id);
			if (Retry && (!Existing || Existing.State !== "Failed")) return Json({Error: "Only failed jobs can be retried"}, 409);
			if (Existing && !Retry) return Json(PublicJob(Existing));
			const Jobs = await this.Storage.list({prefix: "job:"});
			const Pending = [...Jobs.values()].filter(Job => ["Queued", "Preparing"].includes(Job.State));
			const Today = new Date().toISOString().slice(0, 10);
			const Usage = await this.Storage.get("usage") ?? {Day: Today, Count: 0};
			const Count = Usage.Day === Today ? Usage.Count : 0;
			if ((!Existing && Jobs.size >= Limits.Total) || Pending.length >= Limits.Pending || Count >= Limits.Daily) {
				return Json({Error: "Preparation quota reached; no new job was created"}, 429);
			}
			const Job = {Id, Request: Region ?? Existing.Request, State: "Queued", Attempt: 0, Created: Date.now()};
			await this.Storage.transaction(async Transaction => {
				await Transaction.put("job:" + Id, Job);
				await Transaction.put("usage", {Day: Today, Count: Count + 1});
				if (await Transaction.getAlarm() === null) await Transaction.setAlarm(Date.now() + 100);
			});
			return Json(PublicJob(Job), 202);
		});
	}

	async PutImmutable(Key, Document) {
		const Payload = JSON.stringify(Document);
		const Checksum = await Hash(Payload);
		const Existing = await this.Environment.DATA.head(Key);
		if (Existing) {
			Check(Existing.customMetadata?.sha256 === Checksum, "Refusing to overwrite an immutable terrain object");
			return;
		}
		await this.Environment.DATA.put(Key, Payload, {
			customMetadata: {sha256: Checksum},
			httpMetadata: {contentType: "application/json", cacheControl: "private, max-age=31536000, immutable"},
		});
	}

	async Alarm() {
		const Jobs = await this.Storage.list({prefix: "job:"});
		const Job = [...Jobs.values()].filter(Item => ["Queued", "Preparing"].includes(Item.State))
			.sort((First, Second) => First.Created - Second.Created)[0];
		if (!Job) return;
		let AttemptStarted = false;
		try {
			const Staged = await this.Environment.DATA.get("staging/" + Job.Id + ".json");
			let Bundle = Staged ? ValidateBundle(await ReadJson(Staged, Limits.BundleBytes), Job.Request) : null;
			if (Bundle && await this.Environment.DATA.head("datasets/" + Bundle.Manifest.Id + "/manifest.json")) {
				await this.PutImmutable("datasets/" + Bundle.Manifest.Id + "/manifest.json", Bundle.Manifest);
				Job.ManifestId = Bundle.Manifest.Id;
				Job.State = "Ready";
				Job.Error = "";
				await this.Storage.put("job:" + Job.Id, Job);
				return;
			}
			Check(Job.Attempt < Limits.Attempts, "Preparation retry limit reached");
			Job.Attempt += 1;
			AttemptStarted = true;
			Job.State = "Preparing";
			await this.Storage.put("job:" + Job.Id, Job);
			await this.Storage.setAlarm(Date.now() + 660000);
			if (!Bundle) {
				const Processor = this.Environment.PROCESSOR.getByName("elevation-v2");
				const Response = await Processor.fetch(new Request("http://processor/prepare", {
					method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify(Job.Request),
					signal: AbortSignal.timeout(540000),
				}));
				if (!Response.ok) {
					if (Response.status === 422) Job.Attempt = Limits.Attempts;
					throw new Error(await ProcessorFailure(Response, this.Environment.TERRAIN_API_KEY));
				}
				Bundle = ValidateBundle(await ReadJson(Response, Limits.BundleBytes), Job.Request);
				await this.PutImmutable("staging/" + Job.Id + ".json", Bundle);
			}
			const Prefix = "datasets/" + Bundle.Manifest.Id + "/";
			for (const [Path, Pack] of Object.entries(Bundle.Packs)) await this.PutImmutable(Prefix + Path, Pack);
			await this.PutImmutable(Prefix + "manifest.json", Bundle.Manifest);
			Job.ManifestId = Bundle.Manifest.Id;
			Job.State = "Ready";
			Job.Error = "";
			await this.Storage.put("job:" + Job.Id, Job);
		} catch (Error) {
			if (!AttemptStarted) Job.Attempt = Math.min(Limits.Attempts, Job.Attempt + 1);
			Job.Error = String(Error.message ?? Error).slice(0, 200);
			Job.State = Job.Attempt >= Limits.Attempts ? "Failed" : "Queued";
			console.error("Terrain preparation attempt failed", {
				JobId: Job.Id, Attempt: Job.Attempt, State: Job.State, Error: Job.Error,
			});
			await this.Storage.put("job:" + Job.Id, Job);
		} finally {
			await this.Context.blockConcurrencyWhile(async () => {
				const Remaining = await this.Storage.list({prefix: "job:"});
				if ([...Remaining.values()].some(Item => ["Queued", "Preparing"].includes(Item.State))) {
					await this.Storage.setAlarm(Date.now() + 3000);
				} else {
					await this.Storage.deleteAlarm();
				}
			});
		}
	}
}

export async function Deliver(Path, Environment, Head = false) {
	const Route = /^\/v2\/datasets\/([a-f0-9]{64})\/(manifest\.json|packs\/2\/-?\d{1,2}\/-?\d{1,2}\.json)$/.exec(Path);
	if (!Route || !HashPattern.test(Route[1])) return Json({Error: "Unknown dataset route"}, 404);
	const Prefix = "datasets/" + Route[1] + "/";
	const Committed = await Environment.DATA.head(Prefix + "manifest.json");
	if (!Committed) return Json({Error: "Dataset is not published"}, 404);
	const Object = await Environment.DATA.get(Prefix + Route[2]);
	if (!Object) return Json({Error: "Unknown terrain object"}, 404);
	return new Response(Head ? null : Object.body, {headers: {
		"Content-Type": "application/json", "Cache-Control": "private, max-age=31536000, immutable",
		"X-Content-Type-Options": "nosniff", "ETag": Object.httpEtag,
	}});
}
