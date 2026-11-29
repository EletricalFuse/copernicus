# On-demand elevation prototype

This is a separate backend from `../cloudflare`, which still serves the working
Rainier benchmarks. The elevation-only on-demand backend has been deployed and
tested through 20 km. The active preset is the working 2 km Oeschinensee lake test
with Grouped rendering at 60 m. Resolution and triangulation tests have passed.
The new optional **dual-channel coloring requires an updated processor and Worker**;
it has not been deployed automatically. Start with [the coloring guide](../DUAL_COLORING.md),
[the resolution guide](../RESOLUTION.md) or [the lake test guide](WATER.md).
Player-facing coordinate selection is not included yet.

## What is implemented

- Authenticated coordinate requests with immutable prepared-region caching.
- One durable job for matching requests, persistent status, bounded retries, and
  explicit operator retry of failed jobs. A Roblox disconnect does not cancel a
  shared backend job needed by other servers.
- A single GIS processor, isolated in a Linux container. Cloud deployments use
  a Durable Object alarm, not an open Roblox HTTP connection, to own processing.
- `Auto` tries USGS in initial candidate areas covering the contiguous US, much
  of Alaska, Hawaii, and Puerto Rico/USVI; actual full-raster/halo validation decides
  whether that source is usable. Otherwise it uses Copernicus GLO-30 Public.
- Explicit `USGS` or `Copernicus` never silently changes provider. There is no
  per-chunk mixing, invented elevation, or missing-data-to-ocean conversion.
- Validated 2x2 packs in private R2 storage. The manifest is the final publication
  marker; partially written datasets cannot be downloaded through the API.
- Server-only Roblox Secret headers, cancellable job polling, provenance/status
  attributes, and an extra source/preparation line in the completed debug print.
- Optional OpenStreetMap lakes, ponds and reservoirs, cached inside the immutable
  manifest. Shared DEM-derived levels, shoreline refinement, islands, solid blue
  terrain faces, persistent attribution and a separately measured Water compute phase.
- Optional 2 km dual-channel appearance: WorldCover material classification and
  Sentinel-2 flat triangle colors, independently validated and cached in the same packs.

The prototype accepts 2/5/10/20 km radii, 1920 m chunks and 120 m (default) or 60 m
DEM samples. Roblox supports 60/120/240 m mesh spacing; 240 m reuses 120 m data.
The optional request field `ElevationSpacingMeters` selects 60 or 120; explicit
120 is normalized away to preserve existing job/cache identities. Coordinates
are quantized to integer millionths of a degree. The complete rectangular sampling
footprint and halo must stay between 75 degrees south/north and not cross the
antimeridian. Unsupported coverage fails visibly. Render scale, steepness and seed
do not affect the preparation key.

### Vertical references and water

Elevation is in meters, aligned to the existing regional projection, but **vertical
datums are not converted yet**. USGS is explicitly labeled source-native rather
than incorrectly assuming every exported pixel uses NAVD88. Copernicus is EGM2008.
One provider is pinned to each snapshot. Resolving/normalizing vertical references
is a required gate before combining these heights with independently sourced water
levels, especially oceans. The lake prototype avoids mixing independent levels:
each body uses the same region's DEM samples. These are approximate display levels,
not measured lake levels. The current code does not claim datum interoperability.

Persistent caching currently reuses an exact normalized region request. Shared
source-tile caching for overlapping regions is not implemented yet. Copernicus
reads bounded geographic windows from its public COGs; its recorded source hash
identifies the resampled regional grid, not all upstream TIFF bytes. USGS records
the downloaded TIFF hash. Both manifests also record the final sample hash,
source URLs, retrieval time, surface-model type and fallback reason.

GLO-30 Public has coverage gaps and does not provide bathymetry. Missing whole COGs
or invalid samples fail the region; they are not automatically ocean. Provider
attribution travels with every tile and the existing Roblox debug display. See
[Copernicus COG documentation](https://copernicus-dem-30m.s3.amazonaws.com/readme.html)
and [Copernicus dataset specifications](https://dataspace.copernicus.eu/explore-data/data-collections/copernicus-contributing-missions/collections-description/COP-DEM).

## Initial cost and load controls

`src/contract.js` defines intentionally small, account-wide prototype limits:

| Control | Initial value |
| --- | --- |
| Queued/running jobs | 4 total |
| New jobs or explicit retries | 8 per UTC day |
| Retained job identities, including failed jobs | 32 total |
| Automatic job attempts | 2 |
| Processor runtime | 8 minutes per attempt |
| Prepared bundle | 16 MiB maximum |
| Containers | 1, `basic` instance type |

Repeated warm requests do not use new-job quota or start the processor. No automatic
cache eviction or ready-dataset refresh is provided; old manifests and packs remain
available. Source failure does not repeatedly refetch whenever another player joins.
An explicit retry consumes admission quota and only accepts a failed job.
The Container wrapper stops its processor after buffering the response; a 10-minute
idle timer is a backup, not the normal shutdown path. Staged bundles are retained
for restart recovery and count toward stored data.

These limits bound prototype work/storage, not the whole Cloudflare bill: HTTP,
storage operations and other account workloads can still incur charges. Keep the
API key private and review usage. Do not expose unrestricted regeneration remotes
to players. Before a larger rollout, add per-experience admission policy, retention
administration and measured production load tests.

## First test: local Docker + Worker

Docker, Workers Paid and R2 activation were confirmed by the user. No Data Catalog
is needed. Start with this local test before creating cloud resources.

Commands below start in the repository root. Open a fresh PowerShell after Docker
installation so its CLI and credential helper are on PATH.

### Terminal 1: processor

```powershell
docker build --platform linux/amd64 -t copernicus-elevation-processor:local tools/terrain/ondemand
docker run --rm --name copernicus-elevation-local --cpus 0.25 --memory 1g --read-only -p 127.0.0.1:8794:8080 copernicus-elevation-processor:local
```

Keep it running. This port is only for the Worker, not Roblox. Stop it with Ctrl+C
when finished. This image contains only the processor code/dependencies, no source
data or credentials. Its base image and direct Python dependencies are pinned.

### Terminal 2: local Worker and secret

```powershell
cd tools/terrain/ondemand
npm ci
```

Create a local test key once (skip this block if `.dev.vars` already exists):

```powershell
if (Test-Path .dev.vars) { throw '.dev.vars already exists; keep the existing key' }
$Bytes = New-Object byte[] 32
$Generator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$Generator.GetBytes($Bytes)
$Generator.Dispose()
$ApiKey = [Convert]::ToBase64String($Bytes)
"TERRAIN_API_KEY=$ApiKey" | Set-Content .dev.vars -Encoding ascii
```

`.dev.vars` is ignored by Git. Do not share it or put its value in Luau/configuration
files. Start the preview:

```powershell
npm run dev
```

Keep it running at `http://127.0.0.1:8793`. This command uses `wrangler.local.json`,
local R2/DO emulation, and a small loopback processor adapter. Native Windows
Wrangler Container preview is unsupported, even though Docker builds work; this
split preview avoids requiring a separate Linux Node installation. Production
uses `wrangler.json` and the real Container binding, not the loopback adapter.
Never deploy `wrangler.local.json`.

### Terminal 3: validate data delivery

From the repository root:

```powershell
python tools/terrain/ondemand/check_endpoint.py --endpoint http://127.0.0.1:8793
```

Enter only the key value from `.dev.vars` at the hidden prompt. The check requests
a 2 km Rainier region, waits for its job, validates all 12 tiles and shared halos,
then verifies an immediate warm request returns the same dataset ID. Do not compare
its request count with the old fixed-endpoint count: job submission/polling adds
requests. Optional second-source test, after the first passes:

```powershell
python tools/terrain/ondemand/check_endpoint.py --endpoint http://127.0.0.1:8793 --latitude 46.0207 --longitude 7.7491
```

This Swiss Alps location exercises automatic Copernicus selection and a source
geocell boundary. `--provider USGS` or `--provider Copernicus` pins a provider.
Use `--retry-failed` only after resolving a failed job's cause; it consumes one
admission. It cannot refresh or overwrite a Ready dataset. Local state persists
under `.wrangler/state`; do not delete production data to retry a test.

### Studio: first 2 km generation

1. In **File > Experience Settings > Security > Local Secrets**, add
   `EarthTerrainApiKey` with the same local key and domain `127.0.0.1`.
   HTTP requests must remain enabled. Use the server-side secret API, not a
   replicated value. See [Roblox secrets](https://create.roblox.com/docs/cloud-services/secrets).
2. In `ReplicatedStorage/EarthShared/TestPresets.luau`, set
   `WaterTest.Enabled = false`, `OnDemand.Enabled = true`,
   `OnDemand.ServiceUrl = "http://127.0.0.1:8793"`, `RadiusMeters = 2000`,
   `Latitude = 46.8523`, and `Longitude = -121.7603` in the `OnDemand` table.
   The checked-in default is the already-tested 20 km Alps HTTPS configuration;
   change these values explicitly when returning to local elevation-only tests.
   `OnDemand.ElevationProvider` defaults to `Auto`; explicit source modes can be
   selected here without editing networking or meshing modules.
3. Start a fresh Play session with both local terminals running. Copy the completed
   `[Earth] Ready` block, including the added source/preparation line. Report any
   collision or seam problems; absence of such a report continues to mean a pass.
4. Stop Play before editing the origin. Keep 2 km for the first new-location test.

`OnDemand.Enabled = false` restores the unchanged 20 km Rainier HTTPS preset.
Loopback is rejected outside Studio. Preparation time includes job submission,
queueing/polling and manifest retrieval, and is a subset of Fetch, not an additional
phase to add to Elapsed. Cancelled Roblox generations stop polling, while shared
backend preparation can finish and warm the cache.

## Cloud deployment: after the local test passes

These commands create billed cloud resources. They are provided for the next
approved checkpoint, not commands that have already been executed. The new Worker
name is `copernicus-terrain-ondemand`; the old `copernicus-elevation-test` Worker
is untouched. No custom domain or public R2 bucket is required.

From `tools/terrain/ondemand`, with Docker running:

```powershell
npx wrangler whoami
npm test
npm run dry-run
npx wrangler r2 bucket create copernicus-terrain-cache-v2
npm run deploy
npx wrangler secret put TERRAIN_API_KEY
```

Check `whoami` lists the intended account. If you have multiple accounts, select
the correct one before deploying. Keep the bucket private; do not enable its
`r2.dev` public URL or Data Catalog. The dry-run builds an image locally but does
not provision resources. The actual deploy provisions the Worker, Durable Objects
and Container. At first the API fails closed with 503 until the secret is set.

Use a **new production key**, not the local test key. Generate 32 random bytes as
in the local instructions and keep the value in your password manager. Paste it
at Wrangler's secret prompt, then add that same value to the experience's Creator
Dashboard secret named `EarthTerrainApiKey`, restricted to the new Worker hostname.
Do not send the key in chat or put it in ReplicatedStorage. Local Studio Secrets
are separate from the published experience's secrets.

Wait for Container provisioning, then run `check_endpoint.py` against the actual
HTTPS origin printed by deploy. If startup fails, inspect `npx wrangler tail` and
the Container status/logs; do not loosen validation or switch to fake data. Use an
explicit retry after fixing a failed job. Once the data check passes, change
`OnDemand.ServiceUrl` to that origin and start with a **2 km published-server test**.
Do not immediately switch to 20 km or water.

## Current diagnostic: compute-budget comparison

The user has completed the 2 km published USGS test and the 2/5/10/20 km Alps
Copernicus sequence, including fresh-server cached repeats. The current next
test keeps 20 km Alps, Serial execution and the same HTTPS endpoint, with
`ProfileCompute = true` alongside `ProfileBuild = true` in `TestPresets.luau`.
Following two profiled runs, the preset now sets `ComputeBudgetMilliseconds = 3`
while keeping `BudgetMilliseconds = 1.5` for build/fetch. This changes numerical
yield frequency only; HTTP pacing, backend jobs, geometry and collision are unchanged.
Only sync and publish the Roblox place; do not redeploy this backend or clear its
cache. Collect two fresh published-server runs with the Ready, source, Budget
targets, Build profile and Compute profile output, noting any movement lag or
server hitching during generation. Normally expect 384 chunks, 196,608 surface
triangles and 114 requests for the warm snapshot. Cloud-cache reuse does not
reuse Roblox meshes across servers.

See [compute-budget comparison](../README.md#compute-budget-ab-test) for the
recorded 1.5 ms profiles, timing boundaries and how to repeat the baseline. The
diagnostic separates actual budget waits from the remaining wall time; neither
is a pure CPU measurement. Source datum normalization and water remain separate
future work.

## Verification and module map

```powershell
npm test
```

From the repository root, the prepared Windows GIS environment can run:

```powershell
.\tmp\terrain-venv\Scripts\python.exe tools/terrain/ondemand/processor/test_processor.py
lune run tests/luau/elevation_service.luau
lune run tests/luau/world_lifecycle.luau
lune run tests/luau/compute_profile.luau
```

- `src/contract.js`: validation, request identity, quotas, complete pack/seam checks.
- `src/jobs.js`: admission, durable jobs, restart recovery, immutable publication.
- `src/handler.js`: authentication and the allowlisted public HTTP surface.
- `src/index.js`: Cloudflare bindings and Container lifecycle only.
- `src/local.js`: Windows-local transport adapter only; not a production entrypoint.
- `processor/contract.py`: bounded regional projection and tile plan.
- `processor/providers.py`: provider policy and USGS/Copernicus raster adapters.
- `processor/prepare.py`: immutable manifest and pack generation.
- `processor/server.py`: isolated subprocess, deadline, single-job HTTP wrapper.
- `HttpRegionJob.luau`: job submission, identity validation and cancellable polling.
- `HttpTileProvider.luau`: shared manifest/grid checks and existing pack consumption.

Initial checks passed: Python/Node offline tests, all six terrain Luau suites,
the old static export checks, Rojo build, Docker image build, and real-data local
Worker/DO/R2 tests at Rainier and the Swiss Alps. The Copernicus geocell seam test
caught and fixed a missing row in direct raster merging; all sources now warp
onto one aligned regional grid before cropping chunks. These are backend/numerical
checks, not Roblox rendering/collision validation or a cloud deployment/load test.
