async function ReadDetail(Response) {
	const Reader = Response.body?.getReader();
	if (!Reader) return "Empty error response";
	const Chunks = [];
	let Length = 0;
	try {
		while (true) {
			const {done: Done, value: Value} = await Reader.read();
			if (Done) break;
			Length += Value.byteLength;
			if (Length > 4096) return "Error response exceeds the diagnostic size limit";
			Chunks.push(Value);
		}
	} finally {
		await Reader.cancel().catch(() => {});
		Reader.releaseLock();
	}
	const Bytes = new Uint8Array(Length);
	let Offset = 0;
	for (const Chunk of Chunks) { Bytes.set(Chunk, Offset); Offset += Chunk.byteLength; }
	const Text = new TextDecoder().decode(Bytes).trim();
	if (!Text) return "Empty error response";
	if (Text.startsWith("<")) return "HTML gateway response; inspect Container logs";
	if (Response.headers.get("Content-Type")?.includes("json") || Text.startsWith("{")) {
		try {
			const Document = JSON.parse(Text);
			return typeof Document?.Error === "string" ? Document.Error : "Unrecognized JSON error response";
		} catch {
			return "Malformed JSON error response";
		}
	}
	return Text;
}

export async function ProcessorFailure(Response, Secret = "") {
	let Detail;
	try { Detail = await ReadDetail(Response); }
	catch { Detail = "Error response body could not be read"; }
	if (Secret) Detail = Detail.replaceAll(Secret, "[redacted]");
	Detail = Detail.replace(/[\u0000-\u001f\u007f-\u009f]/g, " ").replace(/\s+/g, " ").trim();
	return `Processor HTTP ${Response.status}: ${Detail}`.slice(0, 200);
}
