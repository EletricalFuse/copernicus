# Cloudflare elevation endpoint

This is a dedicated Cloudflare Workers Static Assets project for the four tested
Rainier datasets. It serves prepared JSON files, not Python or terrain-generation
code. Single-tile routes remain available alongside optional 2x2 tile packs.
Preparing this folder does not log in, deploy, change DNS, or switch the game URL.

## Architecture

- `../export_cloudflare.py` reuses the existing tile-service `RegionStore` in
  offline mode. Cached DEM checksums, dimensions, geography, and elevation bounds
  are validated before any export is written. Missing caches fail; no new USGS
  requests or silent fixture fallback occur.
- `../../../dist/earth-cloudflare-packs/assets` contains 540 single tiles, 160 packs,
  four manifests, `/health`, and generated `_headers` rules. The 705 JSON responses
  occupy 3,444,393 bytes, excluding headers and the local inventory. The largest
  pack is 13,115 bytes, below the unchanged 1 MiB response ceiling.
- `../../../dist/earth-cloudflare-packs/inventory.json` records dataset IDs and exact
  file hashes outside the public assets directory. Source TIFFs, the repository,
  credentials, and runtime code are not part of the upload.
- `wrangler.json` publishes only that assets directory under a dedicated Worker
  name. No Worker request handler, R2 bucket, database, or always-running service
  is required for this fixed-data milestone.
- `headers.txt` sets JSON content types, revalidation for manifests, and long-lived
  immutable caching for dataset-hashed tile paths. Unknown paths return 404,
  not a single-page-app fallback. Static missing-dataset responses are 404 rather
  than the local Python service's 409; the Roblox provider fails safely on either.

Cloudflare documents this [assets-only configuration](https://developers.cloudflare.com/workers/static-assets/binding/)
and [custom header handling](https://developers.cloudflare.com/workers/static-assets/headers/).
Static-asset requests currently have no request charge or additional asset-storage
charge; adding Worker code changes the billing model. Review the account plan and
[current billing and limits](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/)
before deployment. No paid resources are provisioned by this project.

These are **public, read-only elevation snapshots**, not a private API. Anyone
with the URL can retrieve them. There is no authentication, dynamic source fetch,
arbitrary URL proxy, or arbitrary-location generation. If private access becomes
necessary, add an authenticated gateway and server-only Roblox secrets separately;
do not put credentials in these assets or ReplicatedStorage.

## Prepare and validate

Run these commands from the repository root using Python 3.10+ and a Node version
supported by the pinned Wrangler dependency. Validation used Node 22.14.0 and
Wrangler 4.131.2. The local dependency does not update global Wrangler or the MCP
bridge package.

```powershell
python tools/terrain/export_cloudflare.py
Push-Location tools/terrain/cloudflare
npm.cmd ci
Pop-Location
python tools/terrain/test_cloudflare_export.py
npm.cmd --prefix tools/terrain/cloudflare run dry-run
```

Exporting the same cache again is idempotent. `--check` verifies the export without
writing. Changed, missing, or unexpected files cause verification to fail; neither
the exporter nor deploy script deletes or silently overwrites existing exports.
Do not add files directly to the public directory. If an intentional exporter or
header change requires rebuilding, first preserve the old output outside its
current location, then export again. Alternatively, `--output` writes a fresh
review-only bundle elsewhere; Wrangler still targets the default directory.

The `deploy` script runs the same cache-to-export verification before Wrangler.
Use that script rather than a direct Wrangler deployment to retain this guard.
This is a local preflight safeguard, not an access-control boundary.

For the Cloudflare runtime preview, use a separate terminal:

```powershell
npm.cmd --prefix tools/terrain/cloudflare run dev
```

It binds to `http://127.0.0.1:8792`, leaving the Studio service on port 8791 alone.
Then run:

```powershell
python tools/terrain/test_cloudflare_export.py --endpoint http://127.0.0.1:8792
```

This checks byte-for-byte manifests and representative neighboring tiles for all
four radii, representative packs, cache/content headers, HEAD/POST behavior, and missing/private paths.
It does not render Roblox meshes. Stop the preview with Ctrl+C when finished.

Batching validation passed all 14 Python export/client/preview tests, the Wrangler
dry-run, the Luau regression suites, and the Rojo build. Real 2 km grids and
numerical seams were checked in both modes through exported files and a temporary
offline Python HTTP service (5 versus 13 requests). Studio source sync was verified.
The user subsequently confirmed the deployment and public endpoint checks passed,
and reported the first successful 2 km published-server batched run below.

The installed Lune HTTP client sends absolute-form request targets, observed in
the Python service log. This Wrangler preview returned 500 for that request form;
curl reproduced 500 with an absolute target and 200 with the normal origin-form
target. Use the Python endpoint validator for Wrangler preview, and `--export`
or the Python service for local Lune checks. No production HTTP code, security
settings, or test success criteria were weakened to accommodate that mismatch.

## Deploy when ready

1. Check the Worker name in `wrangler.json`. The default is
   `copernicus-elevation-test`; use a dedicated unused name, since deploying an
   existing name updates that Worker. Do not target an unrelated Worker.
2. Authenticate through Cloudflare's browser flow on your own machine:

   ```powershell
   npm.cmd --prefix tools/terrain/cloudflare run login
   ```

   Do not paste tokens into chat or source files. If you have multiple accounts,
   select the intended account when prompted, or configure its non-secret
   `account_id` in `wrangler.json`.
3. After reviewing the public data and configuration, explicitly deploy:

   ```powershell
   npm.cmd --prefix tools/terrain/cloudflare run deploy
   ```

   This step uploads the elevation assets and publishes the endpoint. A dry-run
   does not perform it. No custom-domain or DNS changes are configured.
4. Copy the actual HTTPS origin printed by Wrangler, without a path or trailing
   slash. Do not guess your account subdomain. Verify it with:

   ```powershell
   python tools/terrain/test_cloudflare_export.py --endpoint https://YOUR-WORKER.YOUR-SUBDOMAIN.workers.dev
   ```

Cloudflare supports a [`workers.dev` endpoint or a custom domain](https://developers.cloudflare.com/workers/static-assets/get-started/).
The initial deployment uses `workers.dev`; custom-domain setup is a separate
explicit step if desired.

## Connect Roblox after deployment

### Deploy the batching upgrade

The new exporter writes to **`dist/earth-cloudflare-packs`**; Wrangler now targets
that directory. The original `dist/earth-cloudflare` export is retained untouched.
All 546 original public files (including headers) were checked byte-for-byte
against the new bundle. Existing manifest IDs and single-tile URLs are unchanged;
the additional pack URLs use the same dataset-hashed immutable header rule.
No manual deletion, source-data download, dependency update, or DNS change is
needed. This does not add a dynamic Worker handler.

From the repository root, using the already installed/authenticated Wrangler:

```powershell
python tools/terrain/export_cloudflare.py
python tools/terrain/test_cloudflare_export.py
npm.cmd --prefix tools/terrain/cloudflare run dry-run
npm.cmd --prefix tools/terrain/cloudflare run deploy
python tools/terrain/test_cloudflare_export.py --endpoint https://copernicus-elevation-test.darkm4tt3rl0v3r.workers.dev
```

Stop if any command fails. `deploy` updates the existing dedicated elevation
Worker; the other commands do not deploy. The public endpoint validator now
requires pack responses, so it will fail against the old single-only deployment.
Deploy assets first, pass the endpoint checks, then publish the updated Roblox
place and join a fresh server. **Do not test/publish the batched preset before
deploying these assets.** There is no silent single-tile fallback on a pack 404.

At 2 km and 1x, `TileBatchSize = 2` expects 12 chunks, 6,144 surface triangles,
and **5 requests** including the manifest. Set it to `1` in
`ReplicatedStorage/EarthShared/TestPresets.luau` for the 13-request comparison,
then republish and join a fresh server. Compare fresh runs in the same environment
before advancing to 5/10/20 km. Higher stages expect 13/33/113 batched requests.
The Ready log labels the mode. Report seams/collision only if an issue occurs.

The user confirmed the deployment and public endpoint validator both succeeded;
these upgrade commands do not need to be rerun for radius-only changes. Retain
the pack-enabled assets if reverting Roblox to
single-tile mode so any running batched servers can still finish their downloads.

### Troubleshooting HTTP 403

The first deployed check returned Cloudflare `403` with `error code: 1010` for
Python's default `Python-urllib` User-Agent. A direct comparison against the same
`/health` URL returned 200 when only the User-Agent changed to the honest
`Copernicus-Elevation-Validator/0.1` identifier. Cloudflare documents 1010 as a
[client-signature rejection](https://developers.cloudflare.com/support/troubleshooting/http-status-codes/cloudflare-1xxx-errors/error-1010/).

The validator now sends that identifier and `Accept: application/json` for GET,
HEAD, and POST. It still requires the original status codes and exact asset bytes;
403 is never accepted as a successful test. Failures include a bounded body
excerpt and selected diagnostic headers, including the Cloudflare Ray ID.
No Worker redeployment, TLS bypass, browser impersonation, or Cloudflare security
change is needed for this validator correction. Rerun the check from the root:

```powershell
python tools/terrain/test_cloudflare_export.py --endpoint https://copernicus-elevation-test.darkm4tt3rl0v3r.workers.dev
```

If another denial occurs, use its actual error code and Ray ID to diagnose it;
do not assume every 403 is this same issue or disable protection globally. A
successful Python check does not verify Roblox's own HTTP client: keep the fresh
Studio and restricted published-server tests below as separate gates.

On September 15, 2026, all 13 tests passed after this correction: ten offline
export/client tests and three endpoint tests against the deployed HTTPS origin.
No Cloudflare deployment or security settings were changed during the fix.

### Configure the current Roblox test

The single-tile and 2x2 staged published-server generation baselines passed.
`ReplicatedStorage/EarthShared/TestPresets.luau` now starts the 20 km Default-collision follow-up:

- `TileServiceUrl`: `https://copernicus-elevation-test.darkm4tt3rl0v3r.workers.dev`.
- `InitialRadiusMeters`: `20000`.
- `ElevationExaggeration`: `1`.
- `TileBatchSize`: `2` (keep fixed during the collision comparison).
- `CollisionFidelity`: `"Default"`; both 2 km precise and Default comparison runs are recorded.
- `ProfileBuild`: `true` for the current diagnostic run.

Other settings are unchanged. The local Python service is not required for this
HTTPS test. If switching back to loopback for a future comparison, do not publish
that configuration: the loopback HTTP origin is accepted only in Studio.
Expect 384 chunks, 113 requests without retries, 196,608 surface triangles, and
246,528 total triangles. The Ready header identifies the selected radius/fidelity.
Only radius changed from the two recorded 5 km / 1x runs. The user chose to move
directly to 20 km, deferring the 10 km Default stage and 2x Default steepness check;
neither skipped check is treated as passed. Publish the intended place version
and join a fresh server for repeats. Both 20 km Default runs are now recorded;
collision remains consistent with the earlier localized transition floatiness.
`Config.Defaults` retains precise collision. Specifically inspect steep-to-flat
transitions, valleys, and borders, where the user observed localized inaccuracies
in the 2 km and 5 km Default runs. See the [20 km procedure](../README.md#current-20-km-collision-follow-up)
for gameplay checks and rollback; no endpoint redeployment is required.

The first HTTPS Studio run completed with 12 chunks, 13 requests, 2,123.0 ms
Compute, 3,023.7 ms Build, 5.86 s Elapsed, and 3,499 MB whole-server memory.
The second 2 km run (6.03 s Elapsed, 3,560.4 MB) was also Studio. The first
confirmed published-server run completed with 12 chunks, 13 requests, 1,205 ms
Compute, 1,794.5 ms Build, 0.54 s Fetch, 3.56 s Elapsed, and 462.1 MB whole-server
memory. Keep this published baseline separate from the Studio results; memory
is not an isolated terrain allocation.

The 5 km published-server run completed with 32 chunks, 33 requests, 3,256.1 ms
Compute, 4,830.0 ms Build, 5.2 s Fetch, 13.31 s Elapsed, and 484.6 MB whole-server
memory. The user confirmed the Elapsed unit is seconds and seams/collision are
correct, completing the 5 km test gate.

The 10 km published-server run completed with 112 chunks, 113 requests,
11,373.2 ms Compute, 16,396.5 ms Build, 17.7 s Fetch, 45.51 s Elapsed, and
483.2 MB whole-server memory. The user confirmed correct seams and collision,
completing the 10 km test gate. For subsequent reports, the user has specified
that these checks should be treated as passed unless an issue is mentioned.

The 20 km published-server run completed with 384 chunks, 385 requests,
39,633.5 ms Compute, 59,558.8 ms Build, 62.3 s Fetch, 161.58 s Elapsed, and
530.1 MB whole-server memory. The user reported no seam/collision issues,
completing the initial 2/5/10/20 km HTTPS generation baseline at 1x. This does not
establish production load capacity or client frame-rate/memory budgets.

After successful deployment and endpoint validation, the user reported a 2 km
batched run with 12 chunks, 5 requests, 1,206 ms Compute, 1,759.7 ms Build,
0.5 s Fetch, and 3.46 s Elapsed. Memory was not reported. Seams/collision are
treated as passed per the user's reporting convention. Compared with the earlier
single-tile run, request count falls 61.5%; the 0.10 s Elapsed difference alone
does not establish a repeatable speedup.

The user then reported a 5 km batched run with 32 chunks, 13 requests,
3,290.5 ms Compute, 4,940.5 ms Build, 2.0 s Fetch, 10.27 s Elapsed, and 475 MB
whole-server memory. Seams/collision passed per the reporting convention.
Compared with the earlier single-tile 5 km run, Fetch is 3.2 s lower and Elapsed
is 3.04 s (22.8%) lower, while Compute/Build stay close. This is an observed
improvement in one run, not a guaranteed or repeated benchmark result.

The 10 km batched run completed with 112 chunks, 33 requests, 11,937 ms Compute,
16,971 ms Build, 4.4 s Fetch, 33.43 s Elapsed, and 490.4 MB whole-server memory.
Seams/collision passed per the reporting convention. Relative to the earlier
single-tile run, Fetch is 13.3 s lower and Elapsed is 12.08 s (26.5%) lower;
Compute/Build are 5.0%/3.5% higher and whole-server memory is 7.2 MB higher.
This remains a comparison of individual runs, not a guaranteed speedup.

The 20 km batched run completed with 384 chunks, 113 requests, 39,406 ms Compute,
60,055 ms Build, 14.9 s Fetch, 114.4 s Elapsed, and 538.5 MB whole-server memory.
Seams/collision passed per the reporting convention, completing the initial
2/5/10/20 km published batching generation baseline. Relative to the single-tile
20 km run, Fetch is 47.4 s lower and Elapsed is 47.18 s (29.2%) lower, while
Compute/Build remain within 1% and whole-server memory is 8.4 MB higher.
These are observed individual-run comparisons, not guaranteed performance gains.

The first build profile retained the 20 km, 1x, 2x2 generation settings and precise
collision; `ProfileBuild = true` added build-phase diagnostics. For a repeat of
that historical run, explicitly select 20 km and precise collision, publish the
updated place, and join a fresh server. Expect 384 chunks,
196,608 surface triangles (246,528 total), and 113 HTTP requests without retries.
Use `TileBatchSize = 1` for the original 385-request comparison. All pack stages
are already deployed, so no Cloudflare redeployment is needed. Build was
approximately 52.5% of Elapsed in the uninstrumented batched baseline. The profiler separates mesh assembly phases,
content baking, MeshPart/collision creation, cleanup/publishing, and actual budget
waits. These are wall times, not CPU timings. Copy the appended `[Earth] Build profile`
section with the usual Ready log; see [build-phase profiling](../README.md#build-phase-profiling).
The first published profile completed with 384 chunks, 113 requests, 42,230 ms
Compute, 62,711 ms Build, 2.48 s Fetch, 107.52 s Elapsed, and 546.0 MB whole-server
memory. Seams/collision passed per the reporting convention. MeshPart/collision
creation accounted for 52,561.6 ms (83.8% of Build), baking 6,069.3 ms (9.7%), and
budget waits 3,660.1 ms (5.8%). These are user-reported engine/API wall timings,
not local mock measurements or isolated collision CPU costs. The lower Fetch
accounts for the lower overall Elapsed versus the previous run; its cause is
not established. The full breakdown is recorded in the linked profiling section.
The opt-in collision-fidelity diagnostic first compared both modes at 2 km.
The first precise run (A1) completed with 12 chunks,
5 requests, 6,144 surface triangles, 1,322.7 ms Compute, 1,809.3 ms Build,
0.36 s Fetch, 3.51 s Elapsed, and 459.4 MB whole-server memory. Its MeshPart/collision
span was 1,459.1 ms (80.6% of Build); all profile categories plus budget yields
reconcile with Build. Seams/collision passed per the reporting convention.
Precise A2 completed with the same chunk/request/surface counts, 1,220.4 ms Compute,
1,811.3 ms Build, 0.32 s Fetch, 3.37 s Elapsed, and 463.7 MB whole-server memory.
Its MeshPart/collision span was 1,509.0 ms (83.3% of Build), and its phase totals
also reconcile. Seams/collision passed per the reporting convention. Build differs
only 0.11% between A1/A2; their averages are 1,810.3 ms Build, 1,484.05 ms
MeshPart/collision, and 3.44 s Elapsed.
The first `Default` run (B1) retained the same chunk/request/surface counts and
reported 1,203.7 ms Compute, 660.9 ms Build, 2.34 s Fetch, 4.23 s Elapsed, and
459.1 MB whole-server memory. MeshPart/collision was 399.0 ms. Relative to the
precise averages, Build is 63.5% lower and MeshPart/collision 73.1% lower, but Fetch
is 2.00 s higher and Elapsed 0.79 s higher. The cause of that Fetch difference is
unknown. No seam/collision issue was mentioned with B1.
B2 reported the same counts, 1,204.0 ms Compute, 666.1 ms Build, 0.54 s Fetch,
2.43 s Elapsed, and 459.2 MB memory; MeshPart/collision was 404.1 ms. Across B1/B2,
average Build is 663.5 ms (63.3% below precise), and average MeshPart/collision
is 401.55 ms (72.9% below precise). Average Elapsed is 3.33 s versus 3.44 s for
precise because mean Fetch is 1.10 s higher. Keep both runs when comparing timings.
The user found slightly less accurate collision where steep and relatively flat
triangles meet, but traversal remained acceptable in the tested Rainier area.
That localized tradeoff must be checked at larger radii and separately at higher
steepness; it is not equivalent collision accuracy or evidence for other datasets.
A 5 km / 1x `Default` follow-up changed radius only. Both runs completed with
32 chunks, 13 requests, and 16,384 surface triangles. Run 1 reported 3,127.8 ms
Compute, 1,736.2 ms Build, 1.31 s Fetch, 6.20 s Elapsed, and 469.5 MB memory;
Run 2 reported 3,217.2 ms Compute, 1,880.2 ms Build, 1.18 s Fetch, 6.29 s Elapsed,
and 464.2 MB memory. MeshPart/collision was 1,056.4 / 1,063.6 ms. Extra budget
wait time accounts for 94.8% of the 144.0 ms Build difference between runs.
Average Build per chunk is 56.5 ms versus 55.3 ms at 2 km with Default collision.
The user confirmed no invisible walls or cliffs along seams, while the known
floatiness at sudden curve transitions persists. The user subsequently chose
a direct 20 km / 1x test rather than the proposed 5 km / 2x check. The preset now
reflects that radius-only change; no endpoint deployment is required.
Both 20 km runs completed with 384 chunks, 113 requests, and 196,608 surface
triangles. Run 1 reported 38,677.2 ms Compute, 21,510.1 ms Build, 9.30 s Fetch,
69.54 s Elapsed, and 539.1 MB memory; Run 2 reported 39,292.8 ms Compute,
23,120.8 ms Build, 8.97 s Fetch, 71.44 s Elapsed, and 534.7 MB memory.
MeshPart/collision was 12,761.2 / 12,764.0 ms. Average Build is 22,315.45 ms
(64.4% below the earlier profiled precise run), and average Elapsed is 70.49 s.
Extra budget waits account for 94.6% of the Build difference between these runs.
The user reported collision consistent with previous tests; the localized
approximation remains documented, not treated as precise collision. See the
[20 km results](../README.md#recorded-20-km-default-results) for all phase timings.
This completes the current 20 km / 1x generation milestone, not validation of
2x, other locations, client performance, or production load. Runtime and endpoint
settings are unchanged. The subsequently approved next sequence is on-demand
coordinate preparation with provider fallback and persistent caching, optional
water data, then solid walkable blue surfaces. The elevation-only backend is now
implemented and locally tested, but is not deployed; water is not implemented.
See the [first on-demand test](../ondemand/README.md), [backend setup guide](ON_DEMAND_SETUP.md), and the
[feature sequence](../README.md#proposed-next-feature-sequence).
See the [5 km results](../README.md#recorded-5-km-default-results) for the full profiles.
The full 2 km logs are recorded in
[collision-fidelity results](../README.md#recorded-collision-fidelity-results).
No endpoint change is required. Production load and client performance remain separate work.
Successful generation now prints a single `[Earth] Ready` server-log block with
the final metrics for copying. Confirm HTTP/mesh permissions, Ready state, source identity, seams,
collision, memory, and timings. Advance 2, 5, 10, then 20 km after reviewing each
stage. Cloudflare delivery does not remove Roblox's mesh computation, baking,
collision work, or the provider's four-requests-per-second pacing.

## Dataset updates and future locations

This milestone freezes the current snapshots. Do not change a tile under an
existing dataset ID. Before introducing refreshed snapshots, extend the exporter
to retain previous hashed tile paths so servers holding older manifests can
finish their downloads. Changing the manifest without retaining those tiles can
interrupt in-flight generations during an update or rollback.

Future on-demand locations should add a separate bounded preparation worker and
durable tile storage while preserving the manifest/tile contract. Public Roblox
servers should not each trigger independent full DEM downloads. That expansion,
authentication, and mesh-performance optimization are outside this static endpoint.
The optional pack format is fixed at 2x2; arbitrary dynamic batch requests are
not supported.
