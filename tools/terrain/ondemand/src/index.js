import {Container} from "@cloudflare/containers";
import {DurableObject} from "cloudflare:workers";
import {Handle} from "./handler.js";
import {JobCoordinator} from "./jobs.js";

export class ElevationProcessor extends Container {
	defaultPort = 8080;
	sleepAfter = "10m";
	enableInternet = true;

	async fetch(Request) {
		try {
			const Response = await this.containerFetch(Request);
			const Body = await Response.arrayBuffer();
			return new globalThis.Response(Body, {status: Response.status, headers: Response.headers});
		} finally {
			await this.stop();
		}
	}
}

export class TerrainJobs extends DurableObject {
	constructor(Context, Environment) {
		super(Context, Environment);
		this.Coordinator = new JobCoordinator(Context, Environment);
	}
	fetch(Request) { return this.Coordinator.Fetch(Request); }
	alarm() { return this.Coordinator.Alarm(); }
}

export default {fetch: Handle};
