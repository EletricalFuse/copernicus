import {Hash, Json} from "./contract.js";
import {Deliver} from "./jobs.js";

export async function Handle(Request, Environment) {
	const Url = new URL(Request.url);
	if (Url.search || Url.hash) return Json({Error: "Query parameters are not supported"}, 404);
	if (Url.pathname === "/health" && Request.method === "GET") return Json({Service: "earth-elevation-v2"});
	const Promotion = /^\/v3\/heads\//.test(Url.pathname) && Request.method === "POST";
	const Key = Promotion ? Environment.WORLD_ADMIN_KEY : Environment.TERRAIN_API_KEY;
	if (!Key || Key.length < 32) return Json({Error: Promotion ? "World promotion authentication is not configured" : "Terrain authentication is not configured"}, 503);
	const Supplied = Request.headers.get("Authorization") ?? "";
	if (Supplied.length > 512 || await Hash(Supplied) !== await Hash("Bearer " + Key)) {
		return Json({Error: "Unauthorized"}, 401);
	}
	try {
		if (Url.pathname === "/v2/processor-status" && Request.method === "GET") {
			return await Environment.PROCESSOR.getByName("elevation-v2").fetch(new globalThis.Request("http://processor/health"));
		}
		if (Url.pathname.startsWith("/v3/")) return await Environment.JOBS.getByName("terrain-v2").fetch(Request);
		if (Url.pathname === "/v2/regions" && Request.method === "POST"
			|| /^\/v2\/jobs\/[a-f0-9]{64}\/retry$/.test(Url.pathname) && Request.method === "POST"
			|| /^\/v2\/jobs\/[a-f0-9]{64}$/.test(Url.pathname) && Request.method === "GET") {
			return await Environment.JOBS.getByName("terrain-v2").fetch(Request);
		}
		if (Request.method === "GET" || Request.method === "HEAD") return await Deliver(Url.pathname, Environment, Request.method === "HEAD");
		return Json({Error: "Method not allowed"}, 405);
	} catch (Error) {
		console.error("Terrain request failed", String(Error.message ?? Error));
		return Json({Error: "Backend unavailable; inspect Worker logs"}, 503);
	}
}
