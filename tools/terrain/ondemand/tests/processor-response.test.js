import Test from "node:test";
import Assert from "node:assert/strict";
import {ProcessorFailure} from "../src/processor-response.js";

Test("processor failures retain the HTTP status and JSON error", async () => {
	Assert.equal(await ProcessorFailure(Response.json({Error: "Invalid region request"}, {status: 400})),
		"Processor HTTP 400: Invalid region request");
	Assert.equal(await ProcessorFailure(Response.json({Error: "Processor busy"}, {status: 503})),
		"Processor HTTP 503: Processor busy");
});

Test("Container SDK plain-text failures remain distinguishable", async () => {
	for (const [Status, Message] of [
		[503, "There is no Container instance available at this time."],
		[500, "Failed to start container: port did not become ready"],
		[429, "Container startup rate limit exceeded"],
	]) {
		Assert.equal(await ProcessorFailure(new Response(Message, {status: Status})), `Processor HTTP ${Status}: ${Message}`);
	}
});

Test("processor diagnostics redact the API key before clipping and remove control characters", async () => {
	const Secret = "test-only-secret-".repeat(12);
	const Result = await ProcessorFailure(Response.json({Error: `Problem ${Secret}\n\t\u0000${"details ".repeat(80)}`}, {status: 500}), Secret);
	Assert.ok(Result.length <= 200);
	Assert.match(Result, /\[redacted\]/);
	Assert.ok(!Result.includes("test-only-secret"));
	Assert.doesNotMatch(Result, /[\u0000-\u001f\u007f-\u009f]/);
});

Test("oversized error responses are cancelled without exposing a partial body", async () => {
	let Cancelled = false;
	const Body = new ReadableStream({
		start(Controller) { Controller.enqueue(new TextEncoder().encode("private ".repeat(600))); },
		cancel() { Cancelled = true; },
	});
	Assert.equal(await ProcessorFailure(new Response(Body, {status: 502})),
		"Processor HTTP 502: Error response exceeds the diagnostic size limit");
	Assert.equal(Cancelled, true);
});

Test("missing, malformed and HTML error responses preserve status without dumping documents", async () => {
	for (const [ResponseValue, Expected] of [
		[new Response(null, {status: 503}), "Empty error response"],
		[new Response(" ", {status: 503}), "Empty error response"],
		[new Response("<html>gateway details</html>", {status: 503}), "HTML gateway response; inspect Container logs"],
		[Response.json({Unexpected: "private detail"}, {status: 503}), "Unrecognized JSON error response"],
		[new Response('{"Error":', {status: 503}), "Malformed JSON error response"],
	]) {
		Assert.equal(await ProcessorFailure(ResponseValue), `Processor HTTP 503: ${Expected}`);
	}
});

Test("broken response streams do not replace the original HTTP status", async () => {
	const Body = new ReadableStream({start(Controller) { Controller.error(new Error("Private transport detail")); }});
	Assert.equal(await ProcessorFailure(new Response(Body, {status: 500})),
		"Processor HTTP 500: Error response body could not be read");
});
