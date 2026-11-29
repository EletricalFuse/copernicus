# Elevation-only terrain tests

The current startup uses the [preferred Grouped material renderer](MATERIALS.md)
with the working 2 km Oeschinensee lake preset. The user accepted its appearance,
responsiveness and unchanged collision after two published runs per mode.
`Grouped` is now the general default; `Single` remains an explicit generation
option. That renderer change alone needs no cloud redeployment. The elevation-only results below retain
explicit Single presets as historical baselines, not Grouped performance results.

[Adjustable resolution](RESOLUTION.md) adds Low 240 m, Default 120 m and High
60 m mesh spacing. The current startup is the 2 km / 60 m Grouped triangulation
baseline; omitted resolution remains 120 m. The fine-data backend is already
deployed and the optimized mesher passed two published runs. Low and Default
still share existing cached DEM data.

[Dual-channel coloring](DUAL_COLORING.md) adds optional land-cover materials and
flat satellite-derived triangle colors without changing geometry. It is left on
`AppearanceMode = "Legacy"` until the updated Worker and processor are deployed;
follow that guide before switching the 2 km test to `"Dual"`.

The default server bootstrap selects `TestPresets.GetStartup()` from
`ReplicatedStorage/EarthShared/TestPresets.luau`. The retained elevation-only preset
(when both material and water startup tests are disabled) is
**20 km Alps at 46.0207, 7.7491 through the on-demand HTTPS service**, with irregular
triangulation, 1x vertical exaggeration, 2x2 HTTP tile packs, Serial execution, and
`Default` collision and explicit `Single` rendering. Both `ProfileBuild = true` and `ProfileCompute = true` are
enabled. The current [compute-budget test](#compute-budget-ab-test) changes only
the compute target to **3 ms**, retaining **1.5 ms for build/fetch**. Cloud
configuration and Serial execution are unchanged.

The collision and batching results below describe the earlier Rainier tests.
`Config.Defaults` retains precise collision and disables both profilers; the
diagnostic switches are enabled by the test preset rather than global defaults.
The user confirmed the pack deployment and endpoint checks succeeded, followed
by successful 2 km, 5 km, 10 km, and 20 km batched runs. The staged batching
baseline is complete; the 20 km preset remains available for repeat comparisons.
See [cloudflare/README.md](cloudflare/README.md#deploy-the-batching-upgrade).
The user confirmed the earlier local-service 2 km
irregular terrain worked at both 1x and 2x steepness, with two runs at each value.
The grid implementation
passed functional checks through 20 km. Its corrected 10 km baseline was 28.4 s
Build / 33.69 s Elapsed; the reported 20 km Build was about 100 s. These are
user-observed Studio timings, not automated benchmark results. The Cloudflare
endpoint is deployed and its HTTP checks pass. The user confirmed correct seams and
collision in all tested stages, with no terrain gaps or character floating or
sinking while standing. The local geometry milestone and the staged 2/5/10/20 km
published-server HTTPS generation baselines in single-tile and 2x2 modes are
complete. These checks do not
establish full production readiness, client performance, or multi-server capacity.
The existing small bundled summit fixture and `Config.Defaults` remain available
for offline regression tests. There is no automatic fallback from HTTP to fixture
data: a failed request must not masquerade as a successful geographic test.

## Preset

| Setting | Value |
| --- | --- |
| Origin | 46.8523, -121.7603 (Mount Rainier) |
| Transport | HTTPS through the deployed Cloudflare endpoint |
| Initial radius | 20 km for the Default-collision follow-up |
| Tile batch size | 2 (2x2 packs); use 1 for the single-tile comparison |
| Scale | 0.2 studs/meter |
| Samples | 120 meters |
| Chunk width | 1,920 meters (384 studs) |
| Shading | Flat |
| Mesher | Irregular; Grid remains selectable |
| Terrain seed | 1 |
| Vertical exaggeration | 1x for the collision comparison; explicitly editable in the preset |
| Collision fidelity | Default for the follow-up; Config.Defaults retains PreciseConvexDecomposition |
| Elevation origin | 0 meters; world Y offset 64 studs |
| Executor | Serial initially; isolated Actor workers remain optional |
| Build profiling | Enabled in the current preset; disabled in Config.Defaults |
| Scope | Elevation only; surface colors are illustrative |

| Radius | Chunks | Surface triangles | Total triangles including walls/bottoms |
| --- | ---: | ---: | ---: |
| 2 km | 12 | 6,144 | 7,704 |
| 5 km | 32 | 16,384 | 20,544 |
| 10 km | 112 | 57,344 | 71,904 |
| 20 km | 384 | 196,608 | 246,528 |

Both meshers use these same counts at the test preset's spacing. Irregular
triangulation changes point positions and connectivity, not the triangle budget.
The F8 panel displays surface triangles only. `EarthStatus.TotalTriangles` also
includes walls and bottoms; 57,344 surface triangles at 10 km is the expected
count, not missing geometry relative to the 71,904 total-triangle budget.

### Recorded irregular test results

The user reported these Studio results for 5 km:

| Metric | 1x steepness | 2x steepness |
| --- | --- | --- |
| Chunks | 32/32 | 32 |
| Compute | 5,485.7 ms | 5,689.3 ms |
| Build | 8,877.2 ms | 7,633.9 ms |
| Elapsed | 16.55 s | 15.6 s |
| Server memory | 3,986 MB | Not reported |
| Seams | Aligned properly | Aligned properly |
| Collision | No character floating or sinking | No character floating or sinking |

The earlier 2 km memory reading was approximately 3,950 MB. The approximately
36 MB difference is a whole-server reading, not an isolated terrain allocation
measurement. The timing differences alone do not establish a performance benefit
from higher steepness. Seam and collision results include the user's subsequent
confirmation covering all tests.

The user subsequently reported these Studio results for 10 km:

| Metric | 1x steepness | 2x steepness |
| --- | --- | --- |
| Chunks | 112 | 112 |
| Surface triangles | 57,344 | Not reported |
| Compute | 21,338.2 ms | 18,804.5 ms |
| Build | 32,297.7 ms | 25,924.0 ms |
| Elapsed | 57.18 s | 48.28 s |
| Server memory | 4,043.7 MB | 3,993.7 MB |
| Seams | No holes or gaps reported | No holes or gaps reported |
| Collision | No character floating or sinking | No character floating or sinking |

Compared with 5 km at 1x, this is 3.5x as many chunks and approximately 3.45x the
elapsed time. Compute per chunk increased approximately 11.1%, Build per chunk
approximately 4.0%, and whole-server memory by 57.7 MB. These are individual runs,
not controlled benchmarks. The 10 km follow-up at 2x recorded 11.9% lower Compute,
19.7% lower Build, 15.6% lower Elapsed, and 50 MB lower whole-server memory than
the 1x run. This does not establish that higher steepness improves performance.
The user subsequently confirmed correct seams and collision for both runs.

The user reported these Studio results for 20 km:

| Metric | 1x steepness | 2x steepness |
| --- | --- | --- |
| Chunks | 384 | 384 |
| Surface triangles | Not reported | Not reported |
| Compute | 66,203.0 ms | 70,226.2 ms |
| Build | 110,971.4 ms | 96,675.1 ms |
| Elapsed | Not reported | 175.14 s |
| Server memory | 4,070.5 MB | 4,088.6 MB |
| Seams and collision | No gaps, floating, or sinking | No gaps, floating, or sinking |

The expected surface count remains 196,608 at either steepness setting.

Compared with 10 km at 1x, chunk count increased approximately 3.43x and Build
approximately 3.44x. Build per chunk is approximately 289.0 ms versus 288.4 ms,
while Compute per chunk decreased approximately 9.5%. Whole-server memory
increased 26.8 MB. The missing Elapsed reading prevents an end-to-end timing
comparison for 1x. At 20 km, the 2x run recorded 6.1% higher Compute, 12.9% lower
Build, and 18.1 MB higher whole-server memory than the 1x run.

Compared with 10 km at 2x, the final 20 km run has approximately 3.43x the chunks
and 3.63x the Elapsed time, or 5.8% higher Elapsed per chunk. Compute and Build per
chunk increased approximately 8.9% and 8.8%, respectively; whole-server memory
increased 94.9 MB. These individual runs do not establish that steepness causes
the timing differences. Both 20 km generation runs reached the expected chunk
count, and the user subsequently confirmed correct seams and collision across
all tests. The local geometry milestone is complete. Public hosting is deployed;
Roblox HTTPS and published-server results are recorded separately below.

## Geometry controls

Edit the returned settings in `ReplicatedStorage/EarthShared/TestPresets.luau`:

```lua
Mesher                = "Irregular",
TerrainSeed           = 1,
ElevationExaggeration = 1,
```

- `Mesher = "Grid"` restores the original regular topology for comparison.
- `TerrainSeed` changes irregular interior points reproducibly. Boundaries do not
  change with the seed. Point placement depends on the geographic origin and tile
  coordinates, not the requested radius, dataset snapshot ID, or worker order.
- `ElevationExaggeration = 1.5` multiplies vertical differences by 1.5 while leaving
  horizontal distances unchanged. Values below 1 flatten the landscape.
- `WorldOffsetY` moves the entire terrain vertically; it does not change slopes.
- These are server-wide controls. There is no new player UI or client authority
  over the shared world. The F8 panel displays mesher, steepness, and seed.

Steepness is applied around the shared `ElevationOriginMeters`, not independently
around each chunk center. Existing height-limit and world-floor checks remain in
place. Raw geometry stays in meters; surface classifications still use actual DEM
elevations and slopes, not exaggerated elevations. Renderer normals and collision
use the transformed geometry. Future foliage/water must use the same transform.

### Irregular geometry modules

- `TerrainMesher` selects the implementation in both serial and Actor execution.
- `PointSampler` uses bounded minimum-distance rejection sampling with a local
  seeded generator. Boundary points retain the agreed spacing; interior points
  are not a jittered rectangular grid. One center anchor is retained per chunk.
- `PlanarGeometry` supplies orientation and incircle predicates.
- `ConstrainedTriangulator` preserves every rectangular boundary segment, first
  legalizes a boundary fan, then inserts interior points using Delaunay cavities.
  It validates winding, footprint area, edge incidence, point use, and counts.
- `TriangulationIndex` walks neighboring faces to locate each insertion, then
  visits only the connected cavity instead of scanning/copying all faces. Stable
  face IDs preserve the original ordered output. See the
  [60 m optimization benchmark](RESOLUTION.md#triangulation-optimization).
- `MeshAssembly` samples elevations and builds the shared walls/bottoms for both
  `GridMesher` and `IrregularMesher`.

The triangulator is deliberately limited to this rectangular chunk boundary
contract, not arbitrary polygons or holes. Coordinates use 128 integer units per
sample interval, with at most 32 intervals per side. All predicate inputs remain
within 0..4096; determinant intermediate magnitudes stay below 2^53, avoiding
roundoff-driven sign errors without a new native dependency. At 120 m spacing,
point placement is quantized to 0.9375 m, much finer than the source raster.
Sampling attempts and triangulation work are bounded and cancellation-aware.

This does not add adaptive density, LOD, terrain noise, or additional geographic
detail beyond the DEM. Straight chunk-border constraints remain, even though the
interior triangle-grid pattern is removed. Geometry cache keys include the mesher
version and seed; scale, shading, and exaggeration remain renderer-only changes.

Chunks intersect the circle; boundary chunks are not clipped to an exact circle.
The visible footprint therefore extends beyond the nominal radius. The source
export covers the enclosing chunk square plus a one-sample halo. This padding is
required for seamless boundaries and matching slope normals.

## Cloudflare hosting

Cloudflare is the selected public host. The assets-only deployment project and
offline exporter are documented in [cloudflare/README.md](cloudflare/README.md).
It reuses the tested manifests and tiles without changing the Roblox geometry
modules. The deployed origin is
`https://copernicus-elevation-test.darkm4tt3rl0v3r.workers.dev`.
The preset now uses that HTTPS origin at 20 km and 1x with `TileBatchSize = 2`.
The user confirmed deployment and endpoint checks succeeded for the pack assets;
the local Python service is not required. Single-tile published-server results are recorded for
2 km, 5 km, 10 km, and 20 km. The user confirmed correct seams/collision for the
20 km run, completing the staged single-tile HTTPS generation baseline at 1x.
Published batched results are also recorded through 20 km, completing the initial
batching generation baseline. The current collision experiment changes no endpoint
assets or deployment settings.

### Recorded HTTPS results

The user reported these 2 km, 1x runs using the Cloudflare HTTPS endpoint. The
6.03 s run was subsequently confirmed to be Studio, not a published server:

| Metric | Studio run 1 | Studio run 2 | Published server run 1 |
| --- | --- | --- | --- |
| Chunks | 12 | 12 | 12 |
| HTTP requests | 13 | 13 | 13 |
| Surface triangles | Not reported | 6,144 | Not reported |
| Compute | 2,123.0 ms | 1,861.8 ms | 1,205 ms |
| Build | 3,023.7 ms | 3,275.6 ms | 1,794.5 ms |
| Fetch | Not reported | 0.87 s | 0.54 s |
| Elapsed | 5.86 s | 6.03 s | 3.56 s |
| Server memory | 3,499 MB | 3,560.4 MB | 462.1 MB |

The reported counts match the preset. The published run establishes a separate
baseline: compare future published runs against it, not Studio memory totals.
These are whole-server readings, not isolated terrain allocations, and individual
runs do not establish the cause of timing differences. The 5 km published-server
test changed only the radius, keeping 1x and single-tile HTTP requests.
These runs retain single-tile HTTP requests as the baseline for future batching
comparisons.

The user subsequently reported this 5 km published-server run:

| Metric | Result |
| --- | --- |
| Chunks | 32 |
| HTTP requests | 33 |
| Compute | 3,256.1 ms |
| Build | 4,830.0 ms |
| Fetch | 5.2 s |
| Elapsed | 13.31 s |
| Server memory | 484.6 MB |
| Seams and collision | Correct; confirmed by the user |

The counts match the 5 km preset. Compared with the 2 km published run, chunks
increase 2.67x, while Compute per chunk increases only 1.3% and Build per chunk
only 0.9%. Whole-server memory increases 22.5 MB. Fetch rises from 0.54 s to
5.2 s; this metric includes provider pacing and validation, not just network
latency, so this run alone does not identify the cause. The user corrected the
original Elapsed unit to seconds and confirmed correct seams and collision.
The 5 km test gate is complete. The subsequent 10 km run changes only the radius;
seed, scale, spacing, mesher, execution mode, and request behavior remain unchanged.

The user subsequently reported this 10 km published-server run at 1x:

| Metric | Result |
| --- | --- |
| Chunks | 112 |
| HTTP requests | 113 |
| Compute | 11,373.2 ms |
| Build | 16,396.5 ms |
| Fetch | 17.7 s |
| Elapsed | 45.51 s |
| Server memory | 483.2 MB |
| Seams and collision | Correct; confirmed by the user |

The reported counts match the 10 km preset. Compared with the 5 km published
run, there are 3.5x as many chunks and approximately 3.42x the Elapsed time.
Compute per chunk decreases 0.2%, Build per chunk decreases 3.0%, and Elapsed
per chunk decreases 2.3%. Whole-server memory is 1.4 MB lower, not evidence of a
smaller terrain allocation. These individual runs show approximately linear
scaling, not a controlled performance guarantee. Fetch accounts for approximately
39% of Elapsed and still includes provider pacing and validation, not just network
latency. The user confirmed correct seams and collision, completing the 10 km
test gate. The subsequent 20 km run retained 1x and single-tile requests, changing
only the radius.

The user reported this 20 km published-server run at 1x:

| Metric | Result |
| --- | --- |
| Chunks | 384 |
| HTTP requests | 385 |
| Compute | 39,633.5 ms |
| Build | 59,558.8 ms |
| Fetch | 62.3 s |
| Elapsed | 161.58 s |
| Server memory | 530.1 MB |
| Seams and collision | No issues; confirmed by the user |

The chunk and request counts match the preset. Compared with the 10 km published
run, there are approximately 3.43x as many chunks and 3.55x the Elapsed time.
Compute per chunk increases 1.6%, Build per chunk increases 5.9%, and Elapsed
per chunk increases 3.6%. This remains approximately linear scaling across these
individual runs, not a controlled performance guarantee. Whole-server memory
increases 46.9 MB; this is not an isolated terrain allocation or a leak test.
Fetch accounts for approximately 38.6% of Elapsed and includes request pacing,
decoding, and validation, not just network latency. The full region completes in
2 minutes 41.58 seconds; progressive generation allows play before full completion.

The 20 km generation and seam/collision checks complete the initial published
single-tile HTTPS baseline. Optional 2x2 packs are the next A/B experiment;
fewer requests do not imply the same proportional reduction in total build time.

### Optional tile batching

`TileBatchSize = 1` retains the original single-tile provider path; `2` requests
nonoverlapping 2x2 packs. Other values are rejected. `Config.Defaults` retains 1;
the current test preset explicitly selects 2. Batching does not change the mesher,
triangle counts, geometry cache keys, chunk order, collision, or Actor payloads.

| Radius | Chunks | Single requests | Packs | Batched requests |
| --- | ---: | ---: | ---: | ---: |
| 2 km | 12 | 13 | 4 | 5 |
| 5 km | 32 | 33 | 12 | 13 |
| 10 km | 112 | 113 | 32 | 33 |
| 20 km | 384 | 385 | 112 | 113 |

Counts include one manifest and assume no retries. A pack is addressed by
`floor(column / 2), floor(row / 2)`, including negative coordinates, at
`/v1/rainier/<radius>/<dataset>/packs/2/<pack-column>/<pack-row>.json`.
Only tiles belonging to the circular plan are included; edge packs can be partial.
Each member contains the same complete 19x19 halo grid as its single-tile URL.

`HttpTileBatch` owns generation-local pack state. It shares in-flight requests
between scheduler consumers (including Actor mode), validates the entire pack
before releasing any member, and discards each cached grid when consumed. Cache
membership is bounded by the validated plan (at most `MaxChunks`, capped at 512),
not by player travel or an unlimited prefetch queue. Metadata remains until that
provider is released. There is no global tile cache or background fetch task.
All consumers use cancellation checkpoints; failures are shared, not silently
replaced with single-tile requests. Missing pack URLs therefore fail visibly.

HTTP pacing, retries, timeouts, and the 1 MiB response ceiling are unchanged.
`Fetch` counts each actual pack fetch/validation once, not once per waiting tile;
cache hits do not add duplicate fetch time. It remains wall time including pacing,
not pure network latency. The Ready log and `EarthStatus.TileBatchSize` identify
the selected mode. Packs add a small envelope; they reduce request count, not
the elevation samples downloaded. The real 2 km export contains 40,183 response
bytes in batched mode versus 39,327 in single mode, including the manifest.

The pack assets are deployed and the published 2 km, 5 km, 10 km, and 20 km batched
results are recorded below. For repeat A/B comparisons, use fresh sessions with
`TileBatchSize = 1` and `2`, keeping radius and all other settings identical.
Record Ready logs and F8 downloaded bytes/peak memory, mentioning gameplay issues
only if present. Do not compare an in-session regeneration with a cold start:
the geometry cache can alter Compute. The staged batching generation baseline is
complete; retain 2x2 packs for the separate collision-fidelity comparison.

### Recorded batched HTTPS results

The user confirmed both the Cloudflare deployment and public endpoint validator
succeeded, then reported this first 2 km published-server batched run at 1x:

| Metric | Earlier single-tile baseline | Batched run 1 |
| --- | --- | --- |
| Chunks | 12 | 12 |
| HTTP requests | 13 | 5 |
| Compute | 1,205 ms | 1,206 ms |
| Build | 1,794.5 ms | 1,759.7 ms |
| Fetch | 0.54 s | 0.5 s |
| Elapsed | 3.56 s | 3.46 s |
| Server memory | 462.1 MB | Not reported |
| Seams and collision | Not separately reported | Passed per the user's reporting convention |

The 12 chunks and 5 requests match the 2x2 preset: 61.5% fewer requests than
single-tile mode. Compute is essentially unchanged (+0.1%), Build is 1.9% lower,
and Elapsed is only 0.10 s (2.8%) lower. This comparison with an earlier run is
not a controlled, repeated A/B benchmark and does not establish a timing benefit.
The request reduction is confirmed; 2 km memory cannot be compared. The subsequent
5 km batched test changed only radius, retaining seed, scale, spacing, mesher,
execution mode, and 1x steepness.

The user reported this 5 km published-server batched run at 1x:

| Metric | Earlier single-tile baseline | Batched run 1 |
| --- | --- | --- |
| Chunks | 32 | 32 |
| HTTP requests | 33 | 13 |
| Compute | 3,256.1 ms | 3,290.5 ms |
| Build | 4,830.0 ms | 4,940.5 ms |
| Fetch | 5.2 s | 2.0 s |
| Elapsed | 13.31 s | 10.27 s |
| Server memory | 484.6 MB | 475 MB |
| Seams and collision | Correct; confirmed by the user | Passed per the user's reporting convention |

The 32 chunks and 13 requests match the 5 km pack plan. Relative to the earlier
single-tile run, requests decrease 60.6%, Fetch decreases 3.2 s (61.5%), and
Elapsed decreases 3.04 s (22.8%). Compute increases 1.1% and Build increases 2.3%,
so the observed elapsed improvement comes primarily from reduced fetch time,
which still includes pacing and validation. Whole-server memory is 9.6 MB lower;
this does not establish lower terrain allocation. These are individual runs, not
a repeated, controlled benchmark or a guarantee of the same speedup elsewhere.
The 5 km batched test passed; the subsequent 10 km run changed only radius.

The user reported this 10 km published-server batched run at 1x:

| Metric | Earlier single-tile baseline | Batched run 1 |
| --- | --- | --- |
| Chunks | 112 | 112 |
| HTTP requests | 113 | 33 |
| Compute | 11,373.2 ms | 11,937 ms |
| Build | 16,396.5 ms | 16,971 ms |
| Fetch | 17.7 s | 4.4 s |
| Elapsed | 45.51 s | 33.43 s |
| Server memory | 483.2 MB | 490.4 MB |
| Seams and collision | Correct; confirmed by the user | Passed per the user's reporting convention |

The 112 chunks and 33 requests match the 10 km pack plan. Compared with the
earlier single-tile run, requests decrease 70.8%, Fetch decreases 13.3 s (75.1%),
and Elapsed decreases 12.08 s (26.5%). Compute increases 5.0% and Build increases
3.5%, so the observed gain again comes primarily from reduced fetch time.
Whole-server memory increases 7.2 MB; this is not an isolated terrain allocation
or a leak measurement. These individual runs suggest batching helps at this
radius, but do not establish a repeatable speedup or explain all timing variation.
The 10 km batched test passed; the subsequent 20 km run changed only radius.

The user reported this 20 km published-server batched run at 1x:

| Metric | Earlier single-tile baseline | Batched run 1 |
| --- | --- | --- |
| Chunks | 384 | 384 |
| HTTP requests | 385 | 113 |
| Compute | 39,633.5 ms | 39,406 ms |
| Build | 59,558.8 ms | 60,055 ms |
| Fetch | 62.3 s | 14.9 s |
| Elapsed | 161.58 s | 114.4 s |
| Server memory | 530.1 MB | 538.5 MB |
| Seams and collision | No issues; confirmed by the user | Passed per the user's reporting convention |

The 384 chunks and 113 requests match the 20 km pack plan. Relative to the earlier
single-tile run, requests decrease 70.6%, Fetch decreases 47.4 s (76.1%), and
Elapsed decreases 47.18 s (29.2%). Full completion is 1 minute 54.4 seconds versus
2 minutes 41.58 seconds. Compute is 0.6% lower and Build is 0.8% higher, so the
observed gain is almost entirely in the fetch phase. Whole-server memory is
8.4 MB higher; this is not an isolated cache/terrain allocation or a leak test.
Compared with the 10 km batched run, chunks increase 3.43x and Elapsed 3.42x,
with approximately 0.2% lower Elapsed per chunk: approximately linear scaling.
These are individual-run comparisons, not guaranteed or controlled speedups.

The initial published 2/5/10/20 km batching generation baseline is complete.
Retain 2x2 packs as the current test setting and single-tile mode for comparisons.
In that uninstrumented run, Build accounts for approximately 52.5% of Elapsed,
Compute 34.4%, and Fetch 13.0%. The instrumentation below measures Build before
changing execution or increasing pack size; the first published breakdown is
recorded below. Build is wall time, not pure CPU time; production load, client
performance, and repeated memory measurements remain separate validation work.

## Compute-phase profiling

The published on-demand Alps sequence passed at 2, 5, 10, and 20 km. The two
20 km runs reported 384 chunks and 196,608 surface triangles, with the following
pre-instrumentation baseline supplied by the user on 2026-09-17:

| Metric | First run | Cached run |
| --- | --- | --- |
| Requests | 125 | 114 |
| Preparation | 34.25 s | 0.39 s |
| Fetch (includes preparation) | 58.24 s | 17.72 s |
| Compute | 52,967.3 ms | 76,071.2 ms |
| Build | 24,389.6 ms | 26,749.5 ms |
| Elapsed | 135.66 s | 120.62 s |
| Memory | 534.2 MB | 530.6 MB |

The cache works, but the large variation in Compute needs measurement before
retuning budgets or enabling Actors. `ProfileCompute` adds the server ModuleScript
`ComputeProfiler` and appends one `[Earth] Compute profile` block to the existing
completion print. It does not introduce scripts, change geometry/cache keys,
add checkpoints, enable parallelism, or change the budget threshold. Set
`ProfileCompute = false` in the preset to disable it independently of `ProfileBuild`.
Clock/callback overhead can affect timing and the exact number of budget yields;
profiling is diagnostic, not a performance optimization.

| Phase | Work measured |
| --- | --- |
| Points | Deterministic point placement, or regular grid point generation |
| Triangulation | Constrained triangulation, or grid surface index generation |
| Sampling | Elevation, normals, surface colors, and surface vertices |
| Assembly | Coordinate conversion, perimeter/setup, side walls and bottom triangles |
| Cache write | Serial executor's completed-mesh cache insertion |
| Synchronize | Actor worker's return to serial execution; zero in Serial mode |
| Other | Remaining work inside the existing compute timer |
| Budget yields | Actual time inside explicit budget waits, excluded from phase times |

The profile includes aggregate wait time/count, wait time/count for each phase,
mean computed-chunk duration, the slowest computed chunk, and mesh-cache hits.
Both profile summaries put the slowest duration and chunk ID on a separate line.
Compute budget-wait phases print one per line so the trailing cache/synchronization
values remain visible in the narrow Roblox console.
Phase durations plus budget yields reconcile to the existing successful-chunk
Compute total, within rounding. **These are wall times, not CPU measurements**;
unobserved engine scheduling/preemption and garbage collection can still affect
the phase times. The timers exclude HTTP fetch, build, cache lookup and cache-hit
checkpoint waits. Actor samples preserve the existing worker-time boundary:
dispatch/result delivery, parent polling and parent-side cache insertion are not
included. Summed overlapping Actor durations must not be compared directly with
generation elapsed time. No per-vertex clocks, chunk prints, or unbounded history
are retained.

Mesh-cache hits retain the existing zero Compute time and are counted separately;
they are excluded from the mean and slowest computed chunk. A fresh Roblox server
normally has zero mesh-cache hits even when Cloudflare's elevation snapshot is
warm: it still needs to triangulate and build its own meshes. Totals reset per
generation; only successfully built/published chunks contribute, and cancelled
or failed generations do not print a Ready/profile completion block.

Final diagnostics are published to the owned `EarthStatus` instance as
`ProfileCompute`, `ComputeProfileChunks`, `ComputeProfileCacheHits`,
`ComputeProfileTotalMilliseconds`, `ComputeProfileYieldMilliseconds`,
`ComputeProfileYieldCount`, `ComputeProfileMaxMilliseconds`,
`ComputeProfileSlowestTile`, and each phase's `ComputeProfile<Phase>Milliseconds`,
`ComputeProfile<Phase>WaitMilliseconds`, and `ComputeProfile<Phase>WaitCount`.
The client UI is unchanged.

Let Rojo sync and publish the place, then collect **two fresh published-server
20 km Alps runs**, leaving origin, radius, seed, scale, resolution, collision,
Serial execution unchanged. The initial profiling runs used a 1.5 ms budget;
the next budget comparison is described below. Expect Copernicus, 384 chunks, 196,608
surface triangles, and normally 114 requests with the existing warm cloud
snapshot. Copy the Ready, source, Build profile, and Compute profile sections.
No Cloudflare redeployment, cache deletion, or local Docker service is needed.
Offline timing/mocked Actor tests are not measurements of Roblox server or engine
performance. The first published profiles and next experiment follow.

### Compute-budget A/B test

Two user-reported cached 20 km Alps runs at the original 1.5 ms compute/build
budget produced these profiling results on 2026-09-17. Both completed 384 chunks,
196,608 surface triangles and 114 HTTP requests with zero local mesh-cache hits:

| Metric | Profile run 1 | Profile run 2 |
| --- | --- | --- |
| Compute | 77,784.4 ms | 53,088.6 ms |
| Compute excluding explicit budget waits (not CPU) | 7,250.8 ms | 5,020.2 ms |
| Compute budget waits | 70,533.6 ms | 48,068.4 ms |
| Compute wait count | 4,657 | 3,171 |
| Build | 26,557.1 ms | 24,435.4 ms |
| Fetch | 23.78 s | 18.56 s |
| Elapsed | 128.22 s | 96.18 s |
| Memory | 538.3 MB | 531.7 MB |

About 91% of Compute is explicit budget waiting; individual waits average about
15.2 ms in both runs. Most waits occur during triangulation. Non-wait phase time
also varies substantially, so the faster second run is not evidence of a speedup
from the console-formatting change. Compare repeated runs rather than choosing
only the fastest baseline.

`ComputeBudgetMilliseconds` is now a separate setting. Its global default remains
1.5 ms; `TestPresets.Get()` sets it to **3 ms** for the next published test, while
explicitly retaining `BudgetMilliseconds = 1.5`. The latter still governs fetch,
build and parent-side Actor polling. Both values must be finite, positive and no
greater than 8 ms. They are cooperative checkpoint targets, not hard CPU/frame
caps: work between checkpoints and engine calls can exceed them.

Serial meshing supplies the compute threshold only to its existing checkpoint
calls. It does not create or reset a separate clock at each chunk/phase: the same
budget clock continues across fetch, compute and build. The override lasts for
one checkpoint call, so a subsequent build/fetch checkpoint immediately uses the
original threshold again. Actor workers use the compute setting in their own
existing budgets, but Actors remain disabled for this comparison. Cancellation,
forced yields, HTTP pacing, checkpoint placement, collision, geometry and cache
keys are unchanged.

The completion print includes the short line
`[Earth] Budget targets | Compute: 3.0ms | Build/fetch: 1.5ms`, and the owned
`EarthStatus` exposes both `ComputeBudgetMilliseconds` and `BudgetMilliseconds`.
These diagnostics reset with each generation so results can be attributed to the
correct settings. To repeat the baseline, change only
`ComputeBudgetMilliseconds = 1.5` in the preset and republish; keep both profilers
enabled for the comparison.

Sync and publish, then run **two fresh published servers at 20 km Alps** with the
warm cloud snapshot. Share Ready, source, Budget targets, Build profile and Compute
profile. Observe movement responsiveness and any server hitching **during terrain
generation**, not only once it completes. Success requires acceptable gameplay as
well as lower wait/elapsed times; this is an experiment, not a guaranteed speedup
or an adopted production budget. No Cloudflare redeployment or cache deletion is
needed. The 3 ms published results are pending.

## Build-phase profiling

The current 20 km, 1x, 2x2 preset enables `ProfileBuild = true`. Set it to `false`
to disable the diagnostic for an uninstrumented comparison. This adds one server
module, `BuildProfiler`; it does not add scripts, change the client UI, retune the
1.5 ms budget, add checkpoints, change collision fidelity, or change mesh/cache data.
Instrumentation has clock/callback overhead and can slightly affect budget timing;
the new measurements are diagnostic, not an optimization or a zero-overhead promise.

Each completed chunk records these nonoverlapping wall-time categories, excluding
time spent inside the budget's explicit `task.wait()` calls:

| Category | Work measured |
| --- | --- |
| Setup | EditableMesh allocation, palette, and local setup |
| Vertices | Vertex insertion and shared normal insertion in smooth mode |
| Faces | Triangles, face normals, and face colors |
| Bake | `CreateDataModelContentAsync` and associated checks |
| MeshPart/collision | `CreateMeshPartAsync` with the existing collision/render fidelity |
| Finalize | Size, transform, properties, and attributes |
| Cleanup | Temporary EditableMesh destruction |
| Publish | Parenting the completed MeshPart into its generation model |
| Other | Wrapper checks and scheduler bookkeeping between these sections |
| Budget yields | Actual elapsed time inside explicit budget waits, counted separately |

**These are not CPU timings.** Bake and MeshPart/collision retain engine/API wait
time. The MeshPart call combines creation and collision-related work; its timer
cannot isolate collision alone. Budget yields are measured by an optional observer
inside `Budget.New`, not by treating every checkpoint call as a yield. Fetch,
compute, and waiting for the build lock do not contribute to the build profile.
Each scheduler consumer has its own active sample, including Actor execution.

The categories plus Budget yields sum to the same successful-chunk Build wall
total shown in the existing Ready log, within rounding. Chunk count, mean Build,
and the slowest chunk's ID/time are also included. No per-vertex timers, per-chunk
prints, or unbounded sample history are retained. All totals reset on regeneration;
only completed chunks are aggregated. Failed/cancelled chunks have no successful
sample, and failures/cancellations do not print a Ready/profile completion block.

The existing single completion print now appends an `[Earth] Build profile` section
when enabled. Copy both sections together. The final summary is also published to
the owned `EarthStatus` instance as `ProfileBuild`, `BuildProfileChunks`,
`BuildProfileTotalMilliseconds`, `BuildProfile<Phase>Milliseconds`,
`BuildProfileYieldMilliseconds`, `BuildProfileYieldCount`,
`BuildProfileMaxMilliseconds`, and `BuildProfileSlowestTile`. Phase attributes
are published at successful completion (or for completed chunks on failure), not
on every frame/chunk. F8 keeps its existing overall Build display.

For a repeat of the historical 20 km run, explicitly select `InitialRadiusMeters = 20000`
and `CollisionFidelity = "PreciseConvexDecomposition"`, publish the updated Roblox
place, and join a fresh published server. Keep 1x, Serial, and 2x2 packs for
comparison with the 114.4 s baseline. Expect
384 chunks, 196,608 surface triangles, and 113 HTTP requests without retries.
Send the Ready block **and the appended build profile**; no Cloudflare deployment
or Python service is needed. Do not regenerate in an already-loaded server for
the cold-start comparison. Compare repeated measurements before attributing
timing differences to an optimization.

Deterministic tests cover category reconciliation, wait counts, disabled mode,
unchanged mesh output/checkpoints, failure cleanup, concurrent consumer isolation,
per-generation resets, and once-only logging. Actual Roblox API timings must come
from the published-server run; mocks and a Rojo build do not measure them.

### Recorded build profile

The first user-reported published profile used the unchanged 20 km, 1x, Serial,
2x2 preset. Seams and collision passed per the user's reporting convention.

| Metric | Profiled run 1 |
| --- | --- |
| Chunks | 384 |
| HTTP requests | 113 |
| Compute | 42,230 ms |
| Build | 62,711 ms |
| Fetch | 2.48 s |
| Elapsed | 107.52 s |
| Server memory | 546.0 MB |
| Mean chunk Build | 163.3 ms |
| Slowest chunk Build | 649.9 ms (`-9:6@1920`) |
| Budget waits | 1,004 |

| Build category | Wall time | Share of Build |
| --- | --- | --- |
| Setup | 12.2 ms | 0.02% |
| Vertices | 47.3 ms | 0.08% |
| Faces | 307.1 ms | 0.49% |
| Bake | 6,069.3 ms | 9.68% |
| MeshPart/collision | 52,561.6 ms | 83.82% |
| Finalize | 20.8 ms | 0.03% |
| Cleanup | 4.9 ms | 0.01% |
| Publish | 24.0 ms | 0.04% |
| Other | 3.4 ms | 0.01% |
| Budget yields | 3,660.1 ms | 5.84% |

The categories sum to 62,710.7 ms, matching Build within rounding. MeshPart/collision
is the dominant measured Build span, averaging 136.9 ms per chunk and accounting
for 48.9% of overall Elapsed. This localizes the delay to `CreateMeshPartAsync`
and its surrounding checks, not exclusively collision computation: the span
includes any engine/API waits. Setup, Vertices, and Faces together take only
366.6 ms (0.58% of Build). Even eliminating all recorded budget waits would save
only 3.66 s (3.4% of Elapsed) with other timings fixed, so vertex-loop tuning or
removing responsiveness safeguards is not the priority.

Compared with the preceding uninstrumented batched run, Compute increases 2.824 s,
Build increases 2.656 s, Fetch decreases 12.42 s, and Elapsed decreases 6.88 s.
The lower Elapsed therefore does not demonstrate faster mesh building or a
benefit from profiling. The cause of the Fetch difference is not established.
Whole-server memory is 7.5 MB higher; a single reading does not establish a leak.
The slowest chunk is approximately four times the mean, but this sample alone
does not identify why it was slower.

This result motivated the opt-in collision-fidelity A/B test below. No changes
to fidelity, budget, concurrency, radius, or the endpoint were made when recording
the 20 km result. The comparison setting and 2 km preset were added afterward;
both precise baselines and both `Default` runs are recorded below, including the
user's collision-accuracy observations.

## Collision-fidelity A/B test

`CollisionFidelity` is a validated string setting accepting only
`"PreciseConvexDecomposition"` and `"Default"`. `Config.Defaults` retains
`"PreciseConvexDecomposition"`; the test preset now explicitly selects `"Default"`
for the 20 km follow-up after completing the 2 km A/B and 5 km Default runs. Unsupported values
and non-string types fail before starting or cancelling a generation. The setting
changes only the collision option passed to `CreateMeshPartAsync`; it does not
change visual geometry, flat shading, colors, render fidelity, raw-geometry cache
keys, collision depth, scheduling, or the HTTP contract. No new scripts or modules
are required, and there is no silent fidelity fallback.

Roblox documents `Default` as a
relatively fast, less accurate collision approximation; it is not a guaranteed
speedup for this terrain. See the official
[collision fidelity definitions](https://github.com/Roblox/creator-docs/blob/main/content/en-us/reference/engine/enums/CollisionFidelity.yaml).
An unchanged visual mesh does not imply unchanged collision. Reject the alternative
if floating, sinking, or collision errors on slopes or valleys make traversal
unacceptable; record even tolerable inaccuracies rather than treating collision
as identical to the precise baseline.

### Completed 2 km A/B procedure

These steps reproduce the recorded 2 km comparison; the current preset is the
20 km follow-up described below.

1. Select `InitialRadiusMeters = 2000`, `ElevationExaggeration = 1`,
   `TileBatchSize = 2`, and `ProfileBuild = true` in `TestPresets.luau`. Leave the
   seed, scale, spacing, Serial executor, and 1.5 ms budget unchanged throughout.
2. **A / precise baseline (recorded):** select `CollisionFidelity = "PreciseConvexDecomposition"`.
   Publish the place and join a fresh published server. Collect at least two fresh
   server runs with both the Ready block and the appended profile.
3. **B / comparison (recorded):** only the collision field
   changed to `CollisionFidelity = "Default"`. For repeats, republish as needed
   and collect fresh-server runs.
   The Ready header must identify `Default`; an existing server retains its old
   startup settings.
4. Both modes expect **12 chunks, 5 HTTP requests without retries, 6,144 surface
   triangles, and 7,704 total triangles**. Walk and stand on slopes, valleys, the
   summit, and chunk borders; respawn and check collision/raycast alignment.
5. Compare MeshPart/collision, Build, Elapsed, budget waits, and memory alongside
   Compute and Fetch. Keep all runs rather than selecting the fastest. Return
   to precise mode for a repeat if timing variation makes the result unclear.
6. Keep `Default` confined to the diagnostic preset; restore
   `CollisionFidelity = "PreciseConvexDecomposition"` before using it outside the
   experiment or immediately if traversal becomes unacceptable. Do not advance
   radius or select a new normal collision mode until the results have been reviewed.

The Ready header and `EarthStatus.CollisionFidelity` identify the selected mode,
including when profiling is off. Each MeshPart's actual `CollisionFidelity`
property reflects the API option; no duplicate per-part attribute is needed.
Copy the Ready block with its profile so timings cannot be confused between modes.
No Cloudflare redeployment or local Python service is required. Do not use an
in-session regeneration as a cold-start timing comparison: it can reuse geometry
and temporarily retains the previous terrain.

Local tests cover accepted/rejected settings, real enum selection in the mocked
builder, identical visual output/checkpoints/cache keys, cleanup in both modes,
unchanged staged tile plans, and generation-local status/log labels. They do not
simulate Roblox collision decomposition or establish its performance/accuracy.
Bounded overlapping mesh creation remains a separate possible experiment, not a
promised parallel speedup or a change to combine with this fidelity test.

### Recorded collision-fidelity results

The user reported precise baselines **A1** at `12:07:47` and **A2** at `12:12:41`.
Both logs identify Generation 1, 2 km, 1x, Irregular / Serial, 2x2 packs, and
`PreciseConvexDecomposition`. Seams/collision passed per the reporting convention;
no issue was reported in either run.

The first `Default` comparison **B1** was reported at `12:18:23`, with the same
Generation 1, radius, steepness, mesher, executor, and batch size. Seams/collision
also passed per the reporting convention.

The second `Default` comparison **B2** was reported at `12:22:19` with the same
settings. The user observed slightly less precise collision, particularly where
steep triangles meet relatively flat ones, but judged the difference small enough
that terrain traversal still felt realistic. Such transitions appeared relatively
rare in this tested Mount Rainier area. This is qualified acceptance of the
current test, not identical collision or validation for other terrain/steepness.
No seam issue was reported.

| Metric | Precise A1 | Precise A2 | Default B1 | Default B2 |
| --- | --- | --- | --- | --- |
| Chunks | 12 | 12 | 12 | 12 |
| HTTP requests | 5 | 5 | 5 | 5 |
| Surface triangles | 6,144 | 6,144 | 6,144 | 6,144 |
| Compute | 1,322.7 ms | 1,220.4 ms | 1,203.7 ms | 1,204.0 ms |
| Build / profile total | 1,809.3 ms | 1,811.3 ms | 660.9 ms | 666.1 ms |
| Fetch | 0.36 s | 0.32 s | 2.34 s | 0.54 s |
| Elapsed | 3.51 s | 3.37 s | 4.23 s | 2.43 s |
| Server memory | 459.4 MB | 463.7 MB | 459.1 MB | 459.2 MB |
| Mean chunk Build | 150.8 ms | 150.9 ms | 55.1 ms | 55.5 ms |
| Slowest chunk Build | 199.6 ms (`1:-1@1920`) | 199.5 ms (`1:-1@1920`) | 66.1 ms (`0:0@1920`) | 66.2 ms (`1:-1@1920`) |
| Setup | 0.3 ms | 0.3 ms | 0.4 ms | 0.3 ms |
| Vertices | 1.1 ms | 1.3 ms | 1.1 ms | 1.2 ms |
| Faces | 9.6 ms | 9.8 ms | 8.9 ms | 9.5 ms |
| Bake | 192.7 ms | 196.4 ms | 187.7 ms | 188.5 ms |
| MeshPart/collision | 1,459.1 ms | 1,509.0 ms | 399.0 ms | 404.1 ms |
| Finalize | 0.6 ms | 0.5 ms | 0.5 ms | 0.4 ms |
| Cleanup | 0.1 ms | 0.1 ms | 0.1 ms | 0.1 ms |
| Publish | 0.6 ms | 0.7 ms | 0.6 ms | 0.5 ms |
| Other | 0.1 ms | 0.1 ms | 0.1 ms | 0.1 ms |
| Budget yields | 145.1 ms | 93.1 ms | 62.5 ms | 61.5 ms |
| Budget waits | 33 | 30 | 28 | 28 |

Chunk/request/surface counts match the planned 2 km test in all runs. Reported
phase values plus budget yields reconcile with Build: 1,809.3 ms for A1,
1,811.3 ms for A2, and 660.9 ms for B1. B2's displayed categories sum to 666.2 ms
versus 666.1 ms Build, a 0.1 ms rounding difference. MeshPart/collision remains
the dominant Build span at 80.6% / 83.3% / 60.4% / 60.7%, respectively.
These remain wall times, not isolated collision CPU measurements.

Build differs by only 2.0 ms (0.11%) between the precise runs. Inside that total,
MeshPart/collision is 49.9 ms (3.4%) higher in A2 while budget waits are 52.0 ms
lower, so individual phase timings are not identical. The two-run averages are
1,810.3 ms Build, 1,484.05 ms MeshPart/collision, and 3.44 s Elapsed. Whole-server
memory differs by 4.3 MB; these two readings alone do not establish a memory trend.

The two `Default` Build totals differ by 5.2 ms (0.79%), and their MeshPart/collision
spans differ by 5.1 ms (1.28%). The large Build reduction appears in both runs:

| Metric | Precise average (A1/A2) | Default average (B1/B2) |
| --- | --- | --- |
| Build | 1,810.3 ms | 663.5 ms |
| MeshPart/collision | 1,484.05 ms | 401.55 ms |
| Fetch | 0.34 s | 1.44 s |
| Elapsed | 3.44 s | 3.33 s |

Average Build is 63.3% lower and MeshPart/collision 72.9% lower in `Default`.
This is a repeated observation at 2 km / 1x, not a guaranteed speedup at larger
radii or a guarantee of equivalent collision quality. Keep both `Default` runs:
Elapsed ranges from 2.43 to 4.23 s, and its mean is only 3.2% lower because mean
Fetch is 1.10 s higher. B2's lower Fetch accounts for most of its lower Elapsed
versus B1. The cause of Fetch variation is not established, and no endpoint change
is justified by these logs alone.

The 2 km A/B measurements are complete, with the localized collision tradeoff
recorded rather than counted as unchanged accuracy. No runtime or deployment
settings changed when recording B2. The subsequent 5 km follow-up results are
recorded below; no general collision-quality downgrade has been adopted.

### Current 20 km collision follow-up

`TestPresets.InitialRadiusMeters` is now `20000`. This is the only runtime change
from the 5 km runs: keep `CollisionFidelity = "Default"`, `ElevationExaggeration = 1`,
`TileBatchSize = 2`, `ProfileBuild = true`, and the same seed, scale, sample spacing,
Serial executor, and 1.5 ms budget. `Config.Defaults` still uses precise collision.
The user approved moving directly from 5 km to 20 km to save testing time.
The 10 km Default stage and proposed 2x Default steepness check are deferred,
not passed. Two 20 km Default runs are now recorded below; generation and seam
behavior passed with the same localized collision approximation reported at
smaller radii. Earlier precise-collision runs remain historical baselines.

Publish the updated place and join a fresh published server. Verify the Ready
header identifies **20.0 km / 1.00x / Irregular / Serial / 2x2 / Default**. Expect
**384 chunks, 113 HTTP requests without retries, 196,608 surface triangles, and
246,528 total triangles**. Copy the Ready block and appended build profile.

Specifically inspect steep-to-flat transitions, valleys, and chunk borders;
check that standing, walking, and respawning remain acceptable. Report localized
collision inaccuracies even when tolerable, rather than treating them as unchanged
accuracy. Restore precise collision if the approximation becomes unacceptable.
Review this run before changing further settings or adding features. Any later
2x steepness check remains separate; passing at 1x does not validate it. All
required pack assets are already deployed, so no Cloudflare redeployment or
Python service is needed. The 20 km results now support discussing water-body
support versus additional selectable locations. The proposed scope and order
are recorded below; neither feature has been implemented or selected by the user.

### Recorded 5 km Default results

The user reported two fresh-generation runs at `12:29:46` and `12:32:33`, both
Generation 1, 5 km, 1x, Irregular / Serial, 2x2 packs, and `Default` collision.
The user explicitly found no invisible walls or cliffs when running along seams.
The previously observed floatiness at sudden curve transitions remains; this is
a continuing localized accuracy tradeoff, not unchanged collision fidelity.

| Metric | Run 1 | Run 2 |
| --- | --- | --- |
| Chunks | 32 | 32 |
| HTTP requests | 13 | 13 |
| Surface triangles | 16,384 | 16,384 |
| Compute | 3,127.8 ms | 3,217.2 ms |
| Build / profile total | 1,736.2 ms | 1,880.2 ms |
| Fetch | 1.31 s | 1.18 s |
| Elapsed | 6.20 s | 6.29 s |
| Server memory | 469.5 MB | 464.2 MB |
| Mean chunk Build | 54.3 ms | 58.8 ms |
| Slowest chunk Build | 66.0 ms (`1:0@1920`) | 66.4 ms (`2:-1@1920`) |
| Setup | 0.9 ms | 0.9 ms |
| Vertices | 3.0 ms | 3.5 ms |
| Faces | 22.7 ms | 25.3 ms |
| Bake | 509.5 ms | 507.0 ms |
| MeshPart/collision | 1,056.4 ms | 1,063.6 ms |
| Finalize | 1.6 ms | 1.5 ms |
| Cleanup | 0.3 ms | 0.3 ms |
| Publish | 2.0 ms | 1.9 ms |
| Other | 0.2 ms | 0.2 ms |
| Budget yields | 139.6 ms | 276.1 ms |
| Budget waits | 73 | 82 |

Counts match the planned stage. Run 1's displayed phases sum to 1,736.2 ms;
Run 2 sums to 1,880.3 ms versus 1,880.2 ms Build, within rounding. Run 2's Build
is 144.0 ms higher, with 136.5 ms (94.8% of that difference) in additional budget
wait time. MeshPart/collision differs by just 7.2 ms (0.68%). This does not identify
why waits varied or justify removing the frame-budget safeguards.

The two-run averages are 3,172.5 ms Compute, 1,808.2 ms Build, 1,060.0 ms
MeshPart/collision, 1.245 s Fetch, and 6.245 s Elapsed. Average Build per chunk is
56.5 ms versus 55.3 ms in the 2 km Default runs, a 2.2% increase. MeshPart/collision
averages 33.1 ms per chunk versus 33.5 ms at 2 km. These observations suggest the
measured build savings persist through 5 km without a large per-chunk increase;
they do not establish performance or accuracy at 10/20 km.

Against the earlier 5 km precise-collision batched run (4,940.5 ms Build and
10.27 s Elapsed), current average Build is 63.4% lower and Elapsed 39.2% lower.
That earlier run was unprofiled and was not collected as a paired 5 km A/B test;
Fetch also differs. Keep this historical comparison separate from the repeated
2 km fidelity experiment rather than attributing all elapsed savings to collision.
Whole-server memory ranges from 464.2 to 469.5 MB; these are not isolated terrain
allocations or a leak test.

The 5 km / 1x generation and seam checks are recorded, with transition floatiness
explicitly retained as a known limitation. A 5 km / 2x Default check was proposed,
but the user chose to proceed directly to 20 km at 1x instead. No runtime or
endpoint setting changed when recording these results; the later preset change
affects radius only. Precise collision remains the normal configuration default
and available fallback if approximation becomes unacceptable.

### Recorded 20 km Default results

The user reported two runs at `12:40:53` and `12:42:45`, both Generation 1,
20 km, 1x, Irregular / Serial, 2x2 packs, and `Default` collision. Collision
remained consistent with previous tests: no new seam issue was reported, and
the known floatiness at sharp surface transitions remains a quality limitation.

| Metric | Run 1 | Run 2 |
| --- | --- | --- |
| Chunks | 384 | 384 |
| HTTP requests | 113 | 113 |
| Surface triangles | 196,608 | 196,608 |
| Compute | 38,677.2 ms | 39,292.8 ms |
| Build / profile total | 21,510.1 ms | 23,120.8 ms |
| Fetch | 9.30 s | 8.97 s |
| Elapsed | 69.54 s | 71.44 s |
| Server memory | 539.1 MB | 534.7 MB |
| Mean chunk Build | 56.0 ms | 60.2 ms |
| Slowest chunk Build | 66.6 ms (`2:8@1920`) | 66.5 ms (`-7:6@1920`) |
| Setup | 9.5 ms | 10.4 ms |
| Vertices | 38.2 ms | 41.2 ms |
| Faces | 287.9 ms | 300.5 ms |
| Bake | 6,045.2 ms | 6,109.5 ms |
| MeshPart/collision | 12,761.2 ms | 12,764.0 ms |
| Finalize | 15.4 ms | 17.1 ms |
| Cleanup | 2.8 ms | 3.4 ms |
| Publish | 21.1 ms | 22.3 ms |
| Other | 2.3 ms | 2.6 ms |
| Budget yields | 2,326.4 ms | 3,849.6 ms |
| Budget waits | 919 | 1,019 |

Counts match the plan. Displayed categories sum to 21,510.0 / 23,120.6 ms,
within 0.1 / 0.2 ms rounding of Build. The extra budget waits account for
1,523.2 ms (94.6%) of the 1,610.7 ms Build difference, while MeshPart/collision
differs by only 2.8 ms. These are API/engine wall timings, not isolated CPU costs.

The two-run averages are 38,985.0 ms Compute, 22,315.45 ms Build, 12,762.6 ms
MeshPart/collision, 9.135 s Fetch, and 70.49 s Elapsed. Average Build per chunk
is 58.1 ms versus 56.5 ms at 5 km and 55.3 ms at 2 km. MeshPart/collision is
33.2 ms per chunk, close to 33.1 ms at 5 km and 33.5 ms at 2 km. The measured
Default build savings therefore persist through this 20 km / 1x test.

Against the earlier profiled precise 20 km run, average Build is 64.4% lower
(62,711 to 22,315.45 ms), MeshPart/collision 75.7% lower (52,561.6 to 12,762.6 ms),
and Elapsed 34.4% lower (107.52 to 70.49 s). This is a historical comparison to
one precise run, not a new repeated 20 km A/B experiment. Compute and Fetch also
differ. Compute is now about 55.3% of average Elapsed; another performance pass
could target it separately, but these results do not require more tuning before
discussing features. Whole-server memory is 534.7-539.1 MB, not a measurement of
terrain-only allocations or proof about long-running memory behavior.

The 20 km generation milestone is complete at 1x with the recorded collision
tradeoff. This does not validate Default collision at 2x, arbitrary locations,
multi-server load, or client rendering performance. No runtime, preset, or
endpoint settings changed when recording these results.

## Proposed next feature sequence

The user approved the following revised sequence on September 16, 2026. It
supersedes the earlier prepared-location catalog and swimmable-water proposal.
The elevation-only job/provider/cache prototype is now implemented, opt-in, and
locally tested; deployment and gameplay validation remain pending. Follow the
[first local test guide](ondemand/README.md). Water is not implemented. Keep one maintained server script and
one client script, with owned modules and generation-scoped cleanup.

1. **On-demand coordinates, preparation jobs, and persistent caching.** Roblox
   requests a bounded region; a backend-owned job prepares a cache miss. Deduplicate
   matching requests across servers, persist job state, and publish an immutable
   manifest only after all referenced tiles/packs are validated and stored. Use a
   Cloudflare Worker for the API, Durable Objects for coordination, a Container
   for GIS processing, and R2 for persistent data. Do not rely on a Roblox server's
   lifetime or on CDN cache as durable storage. Preserve the existing Rainier URLs
   and regression fixtures. Add job-aware polling, cancellation, authentication,
   quotas, bounded retries, and concurrency/storage limits before public deployment.
2. **Optional cached water data.** Add provider-independent water body IDs,
   shoreline polygons and river/stream paths, with surface heights tied to the
   elevation dataset's vertical reference. Validate coverage and licensing, simplify
   outside Roblox, and preserve land-only behavior when no water layer is requested.
   Missing DEM data must not silently become ocean; water identification and a
   deliberate sea-level surface are separate requirements.
3. **Solid, walkable blue surfaces.** Lakes, rivers, streams, and oceans are colored
   low-poly triangles that players can walk on. No swimming, depth, bathymetry,
   buoyancy, or fluid simulation. Lakes share one body-wide level; rivers and
   streams can slope. Integrate shoreline geometry without cracks, z-fighting, or
   conflicting colliders. The current 120 m grid cannot represent narrow streams
   simply by recoloring existing faces; local refinement needs a bounded budget.

Elevation selection uses separate adapters and an `Auto` policy: reuse a compatible
validated snapshot first, prefer USGS where the full region and sampling halo have
suitable coverage, then try Copernicus after bounded provider failure. Explicit
provider choices fail rather than silently switch. Select one provider per prepared
region, not per chunk. Record the actual source, source hashes, vertical reference,
and fallback reason; normalize alignment, units, nodata, and vertical reference
before combining elevation with other height-bearing layers. USGS bare-earth data
and Copernicus surface-model data can differ even after datum conversion. Never
replace a live dataset's provider or overwrite its immutable tile paths.

Source caching should be reusable across overlapping requests. Prepared-region
identity includes normalized geography, resolution, source identity, and pipeline
version; renderer-only scale and steepness must not duplicate raw elevation data.
Retain the regional projection's limits and fail clearly for unsupported coverage.

The next checkpoint is elevation-only cold/warm-cache and provider-fallback testing,
before water geometry. Local checks do not replace published-server tests. See
[on-demand backend setup](cloudflare/ON_DEMAND_SETUP.md) for Docker, Workers Paid,
and R2 prerequisites. Billing activation and deployment require separate approval.

## Start the local service

This is an optional fallback for future Studio-only comparisons, not a dependency
of the current HTTPS preset. To use it, explicitly set `TileServiceUrl` back to
`http://127.0.0.1:8791` in the preset; never use that origin in a published server.

From the repository root, with Python 3.10+ installed:

```powershell
python tools/terrain/tile_service.py --prepare 20000 --prepare-only
& ./tools/terrain/start_service.ps1
```

Alternatively, run `python -u tools/terrain/tile_service.py` in a terminal and leave
it open. The PowerShell helper starts the same service hidden, writes its PID to
`tmp/earth-service.pid`, and writes logs to `tmp/earth-service*.log`. It does not
install a startup task or change firewall rules. Close a foreground service with
Ctrl+C; for the hidden service, stop the reported Python PID after verifying it
still belongs to this service in Task Manager.

If PowerShell blocks local scripts, use the foreground Python command, or explicitly
permit this one launcher invocation with
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/terrain/start_service.ps1`.
This does not change the machine's persistent execution policy.

The service binds only to `127.0.0.1:8791`. Roblox allows this configured HTTP origin
only in Studio through our provider validation. A published-server test requires
a separate public HTTPS deployment; this helper is not a production web server.
No credentials or external hosting accounts are required for the local test.

Enable HTTP requests and mesh APIs in the experience. Sync/build with
`earth.project.json`, including `StarterPlayerScripts/ClientMain` and `EarthClient`.
Then start a **fresh Play session**. F8 toggles the terrain status panel.
If reusing a local Python service started before batching was added, restart that
service before selecting `TileBatchSize = 2`; do not change the published URL to
loopback.

Successful generation prints one copyable `[Earth] Ready` block in the server
Output/log with generation, radius, steepness, mesher/executor, tile batch size,
collision fidelity, chunks, requests,
surface triangles, Compute, Build, Fetch, Elapsed, and memory. Values come from
the same final status attributes used by F8. Compute and Build are milliseconds;
Fetch and Elapsed are seconds; memory is the whole-server reading in MB. Each
successful regeneration prints its own block; failures and cancellations do not
print a success summary. There are no extra per-chunk or per-client prints.
With `ProfileBuild = true`, the same print includes the build-phase breakdown
documented above; the existing summary values and units remain unchanged.

## Test gates

Do not increase the radius automatically. At each stage:

Reporting convention: the user has specified that, for subsequent reported runs,
seams and collision should be treated as passed unless an issue is mentioned.
Do not request a separate confirmation each time. This convention covers only
those gameplay checks, not unreported metrics or other validation gates.

1. Wait for `EarthStatus.State = Ready`; verify the expected counts above.
2. Inspect the summit and chunk boundaries; walk on terrain and respawn.
3. Record total load time, fetch/compute/build times, downloaded bytes, server
   memory/peak, and client frame time using the environment's performance tools. Memory
   readings are whole-server readings, not isolated terrain allocations.
4. Repeat in a fresh session in the same environment. For local-service tests,
   keep the service's disk cache warm; for published tests, join a fresh server.
5. Test service-down behavior and regeneration/cancellation without duplicating
   workers or destroying unrelated game objects.
6. Advance only after reviewing these results.

Both local-service 20 km generation runs and the user's all-stage seam/collision
confirmation are recorded. The local geometry milestone is complete, and the
2 km, 5 km, 10 km, and 20 km HTTPS published-server results are recorded above.
The user confirmed the 20 km seam/collision checks, completing the staged HTTPS
generation baseline. The deployed packs and 2 km/5 km/10 km/20 km batched runs
also passed, completing the initial batching generation baseline. The first
20 km build profile and 2 km collision A/B results are recorded above. The preset
now starts the 20 km, 1x follow-up with `Default` collision and build profiling enabled.
For each run, publish the intended place version
and join a fresh server; an already-running server retains its old startup preset.
Expect 384 chunks, 196,608 surface triangles in F8 (246,528 total), and 113 HTTP requests
without retries in 2x2 mode (385 in single mode). All four pack stages are already
deployed; no Cloudflare redeployment is needed for repeat runs.
Record Fetch, Compute, Build, Elapsed, memory, and any HTTP errors; check seams and
collision. Copy the server's `[Earth] Ready` block instead of transcribing the
panel, including the appended build profile and mentioning any seam/collision issues.
The first 2 km batched memory remains
unreported; the 5 km, 10 km, and 20 km readings are recorded above. Keep both modes as baselines for
comparison when introducing request batching or other performance changes; Studio
success does not replace published-server tests. Published client frame time,
memory peaks, and production failure/load scenarios remain separate validation.
Record the missing local-service Studio 20 km 1x Elapsed reading if available; otherwise retain it as
unknown rather than estimating it from Compute and Build. Compute and Build
(wall) are milliseconds; Fetch and Elapsed are seconds. Keep the seed, scale,
and source spacing unchanged for any repeat runs. The missing local-service 1x
Elapsed reading remains a historical benchmark gap; it does not invalidate the
completed published-server baseline.
The existing local service and its cached elevation data are unchanged.

During a session, the **server** Command Bar can also request a regeneration:

```lua
game.ServerScriptService.EarthRuntime.Regenerate:Fire({Mesher = "Irregular", ElevationExaggeration = 1.5})
```

Each regeneration overlays the startup preset, not the previous regeneration's
overrides. Supply every setting you want to change together. Prefer fresh Play
sessions for performance comparisons.

The first generation appears progressively; spawning onto terrain waits for all
four center chunks and a successful collision raycast. Regeneration preserves the
previous visible world until its replacement succeeds, so it can temporarily
consume more memory. If an initial generation fails, completed chunks are retained
and marked incomplete instead of removing the ground from beneath players.
Use fresh sessions for comparable radius benchmarks and baked-content budgets.

## Data and limits

The companion service uses the [USGS 3DEP image service](https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer).
It exports one aligned floating-point raster per requested stage, then crops all
tiles from that same snapshot. Adjacent tiles include identical overlapping
samples; Actor jobs receive only one 19 x 19 tile, not the whole regional raster.

`tmp/earth-tiles-v1/<radius>/source.tif` and `source.json` retain the raw raster,
source URL, retrieval time, coordinate system, and SHA-256 checksum. Cached data is
pinned until deliberately replaced; it does not silently refresh mid-session.
`--offline` disables source downloads and requires a cached stage. Only four
allowlisted Rainier stages are supported, not arbitrary coordinates or URLs.

Runtime requests are paced to at most four per second across terrain providers,
with bounded retries, timeouts, cancellation checks, and a 1 MiB response ceiling.
The planner limits total triangles to 300,000 and chunks to 512. Numerical geometry
uses a bounded 16-entry LRU; these are not guarantees of client frame rate or baked
content capacity. Mesh baking still checks Roblox's returned result, including
storage-budget failures. No LOD, distant skyline retention, foliage, or water is
implemented in this milestone. Roblox instance streaming is not reconfigured.

## Validation

```powershell
python tools/terrain/test_tile_service.py
lune run tests/luau/terrain.luau
lune run tests/luau/mesh_shading.luau
lune run tests/luau/material_rendering.luau
lune run tests/luau/build_profile.luau
lune run tests/luau/compute_profile.luau
lune run tests/luau/irregular_terrain.luau
lune run tests/luau/world_lifecycle.luau
lune run tests/luau/elevation_service.luau
lune run tests/luau/elevation_service.luau --export
lune run tests/luau/elevation_service.luau --export --single
lune run tests/luau/elevation_service.luau --live
```

The optional `--export` checks use the generated `dist/earth-cloudflare-packs`
files without network access. The live check requests only the 2 km stage from
the preset's configured endpoint (currently Cloudflare HTTPS, with packs deployed).
Use `--single` for the old mode or `--endpoint http://127.0.0.1:8791` for a
restarted Python service. Use the Python endpoint validator for Wrangler preview:
the installed Lune client sends absolute-form request targets, which returned
500 from this local Wrangler preview (ordinary origin-form requests returned
200). Both Lune modes passed against the Python service and exported files;
this preview/client incompatibility does not relax any validation assertions.
It validates downloaded tiles and numerical meshes
using Lune's HTTP client, not Roblox's client or rendering/collision.
Actual Roblox runs in the target environment remain the gate before advancing
beyond each configured radius; numerical tests do not replace gameplay checks.
