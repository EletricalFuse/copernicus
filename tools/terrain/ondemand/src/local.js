import {DurableObject} from "cloudflare:workers";
import {Handle} from "./handler.js";
import {JobCoordinator} from "./jobs.js";

export class TerrainJobs extends DurableObject {
	constructor(Context, Environment) {
		super(Context, Environment);
		this.Coordinator = new JobCoordinator(Context, {...Environment, PROCESSOR: {getByName() {
			return {fetch(Request) {
				return fetch("http://127.0.0.1:8794/prepare", {
					method: "POST", headers: Request.headers, body: Request.body, signal: Request.signal,
				});
			}};
		}}});
	}

	fetch(Request) { return this.Coordinator.Fetch(Request); }
	alarm() { return this.Coordinator.Alarm(); }
}

export default {fetch: Handle};
