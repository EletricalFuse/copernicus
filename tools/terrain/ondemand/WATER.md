# First lake test: 2 km Oeschinensee

The current follow-up uses the [preferred Grouped renderer](../MATERIALS.md),
accepted after the published 2 km A/B test; Single remains selectable.
Its startup preset takes priority when `TestPresets.MaterialTest.Enabled` is
true, keeps the same 2 km lake geometry and uses the existing endpoint unchanged.

This is an opt-in upgrade. The existing 20 km Alps elevation-only preset and its
Cloudflare cache remain usable. No Worker, Container, bucket or secret is changed
until you explicitly deploy. Start locally; do not increase the water radius yet.

## What this milestone does

- Fetches full OpenStreetMap lake/pond/reservoir polygons, including islands, in
  the GIS processor. It never asks Roblox clients to call public map services.
- Derives one flat level per body from the **same DEM snapshot** used for terrain.
  The median interior elevation is preferred; sub-grid lakes use a bilinear sample.
  Levels are illustrative, not surveyed water levels. Source datums remain explicit.
- Cuts the existing terrain mesh at the shoreline rather than adding a floating
  blue overlay. Water faces are opaque blue, anchored, collidable terrain. Players
  walk across them; there is no swimming, depth, transparency or buoyancy.
- Preserves islands, joins shoreline vertices, and gives both sides of a chunk
  boundary the same height profile. Scale and steepness apply to land and lakes
  together. Colors live in `ReplicatedStorage/EarthShared/SurfaceRules.luau`.
- Caches geometry, levels, source hashes and omissions in the immutable manifest.
  Warm data delivery needs no extra HTTP calls for water: normally 6 requests for
  this 12-chunk on-demand test. Cold job polling can add requests.
- Adds water counts to the completion log and a `Water refinement` compute phase.
  OpenStreetMap credit stays visible when F8 hides the debug panel.

Rivers, streams, canals, intermittent water and oceans are **not implemented**.
Their surface-level rules need a separate pass; missing DEM data is never ocean.
The processor simplifies shorelines by 5 m and omits bodies smaller than 50 m² or
extending outside the complete rectangular DEM footprint. Omissions are reported,
not silently flattened to an arbitrary level. Invalid/partial source data or an
upstream outage fails the job instead of caching an empty successful water layer.
The first pass caps source geometry at 32 bodies / 512 triangles and applies
additional per-chunk vertex, triangle and operation limits. Dense regions can fail
these limits intentionally. The default terrain mesh spacing remains 120 m;
[adjustable resolution](../RESOLUTION.md) also supports 240 m and 60 m. Shoreline
vertices add triangles, so the old 6,144-surface-triangle total is no longer the
expected count for a water test.

## Local setup

Start **Docker Desktop** and wait for the Linux engine to be ready. Stop the old
local processor with Ctrl+C if it is still running. Reuse your existing local
`.dev.vars` key; do not regenerate the production key or create another bucket.

### Terminal 1: rebuild and run the processor

From the repository root:

```powershell
cd C:/Users/darkm/Documents/copernicus
docker build --platform linux/amd64 -t copernicus-elevation-processor:local tools/terrain/ondemand
docker run --rm --name copernicus-elevation-local --cpus 0.25 --memory 1g --read-only -p 127.0.0.1:8794:8080 copernicus-elevation-processor:local
```

The rebuild installs pinned Shapely 2.1.2 alongside the existing GIS dependencies.
Keep this terminal running. If Docker is not found, open a fresh PowerShell after
starting Docker Desktop. Do not reuse an older image lacking the water modules.

### Terminal 2: restart the local Worker

```powershell
cd C:/Users/darkm/Documents/copernicus/tools/terrain/ondemand
npm test
npm run dev
```

Keep this terminal running at `http://127.0.0.1:8793`. This uses local R2/DO state,
not production. Never deploy `wrangler.local.json`.

### Terminal 3: validate the new lake snapshot

From the repository root, run this single short command:

```powershell
python tools/terrain/ondemand/check_endpoint.py --local-lake
```

`--local-lake` sets the local endpoint, Oeschinensee coordinates, 2 km radius and
lake mode. It reads the key directly from the `.dev.vars` beside the validator,
ignoring any stale `TERRAIN_API_KEY` environment variable. No clipboard, hidden
prompt, `try` block or `Remove-Item` cleanup is needed; the key is not printed or
written into the shell environment. This mode cannot be combined with `--endpoint`;
published checks still require an explicitly supplied production key. If the local
key is rejected, restart `npm run dev` so Wrangler reloads `.dev.vars`.

Expect `PASS 12 tiles / 4 packs`, source Copernicus, warm snapshot unchanged,
and at least one lake body. The locally fetched September 17 test data contained
5 bodies, 145 source triangles and one small-body omission. Upstream edits can
change those counts. The validator prints each body's height, sample count, sample
spread and omissions. Large elevation spreads are a reason to inspect shorelines,
not evidence of surveyed water levels. The first request also queries Overpass;
public-service availability can delay or fail a cold job. Use `--retry-failed`
only after resolving the cause; retries consume a new-job admission.

## Studio preset

1. Confirm Studio's local `EarthTerrainApiKey` secret matches `.dev.vars`, with
   domain `127.0.0.1`. HTTP and mesh API access must remain enabled.
2. Sync the updated source. In `ReplicatedStorage/EarthShared/TestPresets.luau`,
   change **`WaterTest.Enabled = true`**. Leave its default loopback URL, coordinates
   `46.498, 7.727`, and 2,000 m radius. `WaterTest` takes precedence over `OnDemand`.
3. Start a fresh Play session. Expect 12 completed chunks, a nonzero blue-triangle
   count, a water summary, and `Water refinement` in the compute profile. Total
   triangles depend on both the polygon geometry and irregular terrain seed.
4. Walk across the lake and shores, especially chunk boundaries. Check flat blue
   surfaces, no overlays/flickering, no swimming, and no holes, invisible walls or
   unexpected height steps. Default collision retains its previously accepted
   approximation; report any new shoreline floatiness.
5. Copy the completion blocks. First test at 1x steepness; after it passes, repeat
   at 2x. Do not change radius, sampling density or execution mode simultaneously.

Set `WaterTest.Enabled = false` to restore the unchanged 20 km Alps HTTPS preset.
No public deployment is necessary for the local test. Mathematical seam/manifold
tests passed against real lake data; Roblox baking, collision and appearance still
need this in-engine check. Docker image validation was unavailable during the
implementation session because Docker Desktop's engine was not running.

### Published backend validation: September 19

After the production key rotation, the stored Oeschinensee lake job was explicitly
retried once and reached Ready. The HTTPS validator passed all 12 tiles / 4 packs,
with Copernicus / EGM2008, 5 lake bodies, 145 source triangles and one omitted
sub-50-square-meter body. The preparation/check took 49.95 s across 24 requests,
including polling. A separate warm check took 0.84 s across 7 requests and reused
the same snapshot. These are backend validator timings, not Roblox generation
timings; the validator includes an additional warm submission.

The reported HTTP 400 was not reproduced with the documented request. The local
validator now includes the failing method/path and a bounded, key-redacted JSON
error reason instead of only the generic urllib HTTP error. This validator change
does not require another Worker deployment or Roblox publish. Next, test a fresh
published Roblox server at 2 km / 1x with the matching production secret and 120 m
shoreline transition. The cached Ready job no longer needs `--retry-failed`.

### Shoreline transition comparison

The shoreline correction is entirely in Roblox. Keep the existing local services
running, sync the updated Luau, and start a fresh **2 km / 1x** session. No Docker
rebuild, Worker restart/deployment, new source request or cache purge is needed.

`WaterTest.ShorelineBlendMeters` in `TestPresets.luau` defaults to **120**. This is a
real-world width before render scaling: 120 m becomes 24 studs at the test's scale.
Set it to **0** to compare the old abrupt bank heights; the prototype permits
0–240 m. Changing this setting invalidates only the local mesh cache, not the
prepared elevation/water snapshot. Leave radius, seed, spacing and steepness
unchanged while comparing. The completion log prints `Shoreline transition: 120 m`.

Land vertex heights approach the lake level continuously near its edge, then
return to the original terrain height across the band. Nearby lake bands combine
without a hard nearest-lake switch. Geometry selection includes a shoreline halo
so even a land-only neighboring chunk uses the same border heights. Conforming
triangle centers use the same height field instead of averaging already-flattened
shore heights. The existing lake outline, islands, blue faces, flat shading and
solid collision remain; this is not normal smoothing or a new water overlay.

No triangles were added for this correction. Against the same cached Oeschinensee
fixture and seed, totals remain **8,312 surface / 1,560 blue triangles**. Land faces
touching water vertices with slopes above 80 degrees fell from **101 to 4** in the
offline comparison; some steep natural banks can remain. Both chunk axes passed
seam checks, including a synthetic lake lying just outside its neighbor's bounds.
Appearance and Default collision still require another Studio walk-through;
report the updated log and compare the previously pointed-out banks before trying
2x steepness. Height interpolation across existing faces can extend the visible
transition beyond the nominal width by part of a terrain cell.

## Published test, only after local validation

The existing cloud Worker **does not understand the lake pipeline until upgraded**.
With Docker running, from `tools/terrain/ondemand`:

```powershell
npm test
npm run dry-run
npm run deploy
```

The final command updates the existing Worker and Container and may incur normal
Cloudflare charges. It reuses the bucket, bindings and production secret. Do not
skip the Container rollout: both processor and Worker need the upgrade.
Then run the validator with your production key and HTTPS endpoint, retaining
`--latitude 46.498 --longitude 7.727 --radius 2000 --water Lakes`. After it passes,
set `WaterTest.ServiceUrl` to the existing HTTPS origin, confirm the published
Roblox secret is scoped to that hostname, sync/publish, and test in a fresh server.
Never put a secret in `TestPresets` or any replicated script.

Elevation-only request keys keep `earth-elevation-v2-1` and omit `WaterMode`.
Lake requests explicitly send `WaterMode: "Lakes"` and use `earth-lakes-v1`.
Existing Ready snapshots are never overwritten or purged. A newly prepared lake
region consumes normal preparation quota even if elevation-only data for those
coordinates already exists. Geometry and packs use the existing manifest-last
publication rule, so failed preparation cannot publish partial lake data.

### Diagnosing a failed published preparation

Publishing the Roblox place does not update Cloudflare. `Unexpected request fields`
after enabling lakes usually means the Worker still has the elevation-only
contract; deploy the updated Worker **and** Container as described above.

`Processor unavailable` from the older diagnostic code hides the processor's HTTP
status and response. It does not establish whether the cause is Container startup,
capacity, request rejection or a Python failure. The updated Worker reports a
bounded `Processor HTTP <status>: <detail>` message and logs the job ID, attempt and
state. JSON processor errors and plain-text Container SDK errors are supported;
oversized/HTML responses are summarized, control characters are removed, and the
terrain API key is redacted. No request headers or source payloads are logged by
this diagnostic helper.

The production configuration enables Cloudflare observability for Worker/Container
logs, with automatic Worker invocation logs disabled. This takes effect on deploy
and cannot recover logs from before logging was enabled. Log storage/ingestion may
incur normal Cloudflare charges. See [Container logging](https://developers.cloudflare.com/containers/faq/#how-do-container-logs-work).

After deploying the diagnostics, inspect **Workers & Pages >
copernicus-terrain-ondemand > Observability**. A live Worker log stream is also
available from the on-demand directory:

```powershell
npx wrangler tail --format pretty
```

Failed jobs remain failed across deployments and Roblox server restarts. Do not
change coordinates, clear R2, rotate keys or repeatedly join new servers to force
recomputation. Once the cause is fixed, or when making one explicitly monitored
diagnostic attempt, use the validator's `--retry-failed` option with the same
region. From `tools/terrain/ondemand`, keep this command on **one line**:

```powershell
python check_endpoint.py --endpoint https://copernicus-terrain-ondemand.darkm4tt3rl0v3r.workers.dev --latitude 46.498 --longitude 7.727 --radius 2000 --water Lakes --retry-failed
```

Use the **production** key at the hidden prompt (typing does not echo), or supply
it through `TERRAIN_API_KEY` as before and remove that environment variable when
finished. Never share keys or authorization headers in logs/chat. An explicit retry
consumes one new-job admission and retains the existing two-attempt limit; a Ready
snapshot is reused, never overwritten. Copy the exact new failure and matching
processor log lines if it fails again. An inactive Container between jobs is
expected because the wrapper stops it after reading each response.

### Production key recovery

The rotated production key is backed up locally as
`.secrets/production-key.clixml` beside this guide. It is a Windows-encrypted
SecureString, not a plaintext key, and `.secrets/` is ignored by Git and excluded
from the Docker image and Roblox project. The existing `.dev.vars` remains the
separate local-test key.

From `tools/terrain/ondemand`, this single command copies the production value
without printing it:

```powershell
Set-Clipboard -Value ([System.Net.NetworkCredential]::new('', (Import-Clixml '.secrets/production-key.clixml')).Password)
```

Decrypt using the same Windows account on the same computer that created the
backup. Save the value in a password manager as well; the encrypted file alone is
not a portable backup. Do not paste the value into chat, source files or commands.
Clear the clipboard after updating the secret and finishing the check.

After rotating the Worker secret, manually update the published experience's
`EarthTerrainApiKey` in Creator Dashboard with the matching value and domain
`copernicus-terrain-ondemand.darkm4tt3rl0v3r.workers.dev`. Do not replace the Studio
loopback secret or change the service URL. Until Roblox is updated, its old key
will receive 401. The rotation does not retry failed terrain jobs or clear caches.

## Structure and attribution

- `processor/water.py`: bounded OSM query, polygons/islands, source-derived levels,
  simplification, triangulation and provenance; `processor/prepare.py` integrates it.
- `src/water.js` and `EarthShared/WaterData.luau`: validate the immutable water
  contract on both delivery boundaries and select geometry per chunk.
- `EarthShared/WaterMesher.luau`: shoreline clipping and shared boundary levels.
- `EarthShared/ShorelineBlend.luau`: bounded land-height falloff and overlapping
  lake influences, independent of clipping, rendering and backend data.
- `EarthShared/WaterTopology.luau`: vertex welding and conforming triangle edges.
- Existing `MeshAssembly`, `MeshBuilder`, profiler and debug modules integrate the
  result; no additional server/client entry scripts or global water systems.

Water geometry is from [OpenStreetMap contributors under ODbL 1.0](https://www.openstreetmap.org/copyright).
Retain the visible credit and metadata; review the license's attribution and
share-alike requirements before redistributing a derived database or changing
distribution. Elevation-provider attribution also remains in every manifest/tile.
The processor follows a small, bounded cached-query approach to the
[public Overpass service](https://dev.overpass-api.de/overpass-doc/en/preface/commons.html),
not a production SLA. Higher-volume use needs an appropriate service arrangement.
Full geometry is requested without output clipping; incomplete relations fail
rather than inventing missing shores. Polygon constraints and holes use
[Shapely constrained triangulation](https://shapely.readthedocs.io/en/stable/reference/shapely.constrained_delaunay_triangles.html).

Offline tests: `npm test` in this directory; Python unittest discovery under
`processor` with the GIS environment; and `lune run tests/luau/water.luau` plus
`water_credit.luau` from the repository root. The optional local generated bundle
can be checked with `lune run tests/luau/water.luau tmp/oeschinensee-water.json`;
it is a development artifact, not shipped source data or a production cache.
