# Terrain resolution

Resolution is now a per-generation setting, independent of world scale, radius,
steepness and rendering mode. Omitted resolution remains **120 m**. The current
2 km Oeschinensee Grouped startup uses **60 m** for the triangulation comparison,
following the successful backend deployment and initial published tests below.

| Preset | `SampleSpacingMeters` | DEM spacing | Base surface triangles per chunk |
| --- | ---: | ---: | ---: |
| Low | 240 | 120 | 128 |
| Default | 120 | 120 | 512 |
| High | 60 | 60 | 2,048 |

Smaller spacing means finer detail. Counts exclude shoreline refinement, skirts,
bottoms and the additional collision copy used by Grouped rendering. At 0.2
studs/meter the nominal mesh spacing is 48, 24 or 12 studs respectively; irregular
points are not a regular grid. Halving spacing roughly quadruples base surface
triangles, but does not guarantee a particular compute/build time.

## Changing the setting

In `ReplicatedStorage/EarthShared/TestPresets.luau`, change
`MaterialTest.SampleSpacingMeters` to `240`, `120` or `60`. This block takes
startup precedence while enabled. `WaterTest` and the elevation-only `OnDemand`
block each have their own spacing setting for when those presets are active.
Restart generation to apply it; this does not change existing meshes in place.

For other callers, `TestPresets.GetMaterials(RenderMode, SampleSpacingMeters)`
and `TestPresets.GetOnDemand(ServiceUrl, Latitude, Longitude, RadiusMeters,
ElevationProvider, RenderMode, SampleSpacingMeters)` accept the same optional
spacing. Omitted spacing is 120. `WorldService:Generate(Settings)` also accepts
`SampleSpacingMeters` as part of the normal immutable settings snapshot.
The `Resolution.Presets` module exposes the Low/Default/High numeric values.

The legacy static Rainier export supports Default and Low only. High requires
the on-demand endpoint. Bundled 30 m fixture settings are unchanged; this feature
does not enable 30 m meshes in 1,920 m HTTP chunks. Those would exceed the
existing irregular mesher's 32-segment-per-side limit.

The completion log now includes both mesh and delivered DEM spacing, for example:

```text
[Earth] Resolution | Mesh: 60 m | DEM: 60 m
```

`EarthStatus` exposes `SampleSpacingMeters` and `ElevationSpacingMeters`; the
latter resets before fetching a new manifest. The F8 panel labels mesh spacing
explicitly. No player-facing selector or per-player/distance-based LOD is added.

## Backend and cache compatibility

- Chunk footprints remain 1,920 m, with unchanged circular plans and 2x2 packs.
  A warm 2 km on-demand generation still needs six Roblox requests; preparation
  polling adds requests for a cold job. Higher resolution increases payload size,
  not the number of packs.
- Low meshes reuse the same 120 m DEM snapshot as Default. Default requests and
  cache identities remain unchanged; there is no forced regeneration/migration.
- High adds `ElevationSpacingMeters: 60` to the preparation request. USGS and
  Copernicus adapters prepare a genuine 60 m regional sampling grid rather than
  subdividing an existing 120 m snapshot. The new request has its own cached job,
  dataset identity and mesh cache entries. Cold preparation consumes admission
  quota; subsequent matching requests reuse it.
- The backend accepts DEM spacing 60 or 120. Omitted/explicit 120 canonicalize to
  the old request. Mesh spacing 240 is not sent to the backend.
- Tile grids include a one-sample halo: 19x19 at 120 m, 35x35 at 60 m. Validators
  use the manifest's data spacing, not the chosen mesh spacing. Inconsistent job,
  manifest or tile resolution is rejected rather than silently downgraded.
- Lake geometry remains clipped, flat and walkable. Lake heights use the same
  requested DEM snapshot, so fine-data levels can differ slightly from old levels.
  Shoreline transition stays 120 **meters**, not a count of mesh samples.

All existing response, chunk, triangle, quota and processor limits remain in
place. Grouped counts both visual and collision geometry. With the current
300,000-triangle ceiling, High Grouped elevation-only plans fit at 2/5 km, not
10/20 km. Default Grouped does not fit 20 km; Low Grouped's base plan does.
Actual refinement is checked again before each chunk build. Lakes remain limited
to 2 km. These are safety allowances, not performance certifications; do not
raise limits simply to bypass them.

## Deploy before selecting High

Both the Worker contract and processor changed. Do not switch a published world
to 60 m against the old endpoint: it will reject the new request field. Default
and Low retain the legacy request and can still use the existing deployment.
No secrets, R2 bindings or domains need changing.

With Docker Desktop running, execute this single command from the repository root:

```powershell
npm.cmd --prefix tools/terrain/ondemand run deploy
```

This uses the existing Wrangler configuration to build/deploy the updated
processor container and Worker. Deployment and live preparation are **not** run
automatically by this implementation.

Alternatively, for a local Studio test, stop the old local services, then rebuild
and run the processor from the repository root in terminal 1:

```powershell
docker build --platform linux/amd64 -t copernicus-elevation-processor:local tools/terrain/ondemand
docker run --rm --name copernicus-elevation-local --cpus 0.25 --memory 1g --read-only -p 127.0.0.1:8794:8080 copernicus-elevation-processor:local
```

In terminal 2, from the repository root:

```powershell
npm.cmd --prefix tools/terrain/ondemand run dev
```

In terminal 3, from the repository root, validate the fine lake dataset without
copying/pasting a key (the existing `.dev.vars` is read privately):

```powershell
python tools/terrain/ondemand/check_endpoint.py --local-lake --spacing 60
```

For a production check, use the existing HTTPS endpoint/key flow with `--spacing
60`, `--latitude 46.498 --longitude 7.727 --radius 2000 --water Lakes`. Keep the
whole Python invocation on one PowerShell line. The validator reports requested
mesh spacing and actual DEM spacing and verifies warm snapshot reuse. It checks
source data, not Roblox geometry or collision.

### Recovering a failed preparation

Failed jobs remain failed across deployments and Roblox server restarts. If the
Worker accepted the 60 m request but preparation returned `Processor HTTP 400:
Invalid region request`, verify the updated processor deployment before retrying.
Do not change coordinates, lower resolution or delete caches just to bypass the
failed job. The processor's generic error alone does not identify whether it
rejected the schema or HTTP body framing.

Once the deployment is verified, this command explicitly retries the matching
failed job using the existing production-key prompt/environment flow. Run it
from the repository root on one PowerShell line:

```powershell
python tools/terrain/ondemand/check_endpoint.py --endpoint https://copernicus-terrain-ondemand.darkm4tt3rl0v3r.workers.dev --latitude 46.498 --longitude 7.727 --radius 2000 --water Lakes --spacing 60 --retry-failed
```

A retry consumes one admission and may run the paid processor. A Ready job is
reused, not regenerated. After PASS, start a fresh Roblox server; an already
failed game generation does not automatically resume.

The first published 60 m lake request was recovered this way: the unchanged
request passed with 12 tiles / 4 packs, Copernicus, 60 m DEM spacing and unchanged
warm-snapshot identity (11 validator requests, 10.21 s). No configuration, key,
or code change was required for recovery. The original rejection's exact cause
was not captured by the generic processor diagnostic. This confirms endpoint
recovery, not the Roblox geometry/performance benchmark.

## First benchmark

After deployment succeeds, select `MaterialTest.SampleSpacingMeters = 60` and
sync/publish the Roblox changes. Keep 2 km, Grouped, the same lake origin, 1x
steepness, Default collision and existing compute/build budgets. For local Studio,
use `WaterTest.ServiceUrl = "http://127.0.0.1:8793"` and the local Roblox secret;
published servers must retain the production HTTPS URL and production secret.

Run twice to separate cold preparation from the warm cache. Report the completed
summary, resolution line, render counts and profiles; inspect shoreline/seam
continuity, collision and responsiveness while moving. Compare warm-to-warm with
the accepted 120 m Grouped baseline. Return the setting to 120 to restore that
resolution; no cache deletion or backend rollback is needed.

Offline regression coverage includes all three mesh resolutions, both meshers,
lake area/manifold/seam checks, source-grid dimensions and byte limits through
20 km, real synthetic TIFF readers for both providers, legacy cache identity,
warm-job deduplication, malformed responses, and resource-budget rejection.
The completed published baseline and the next comparison are recorded below.

## Triangulation optimization

The user completed two warm published 2 km / 60 m / Grouped runs with matching
counts and normal seams/collision. Their pre-optimization baseline is:

| Metric | Run 1 | Run 2 |
| --- | ---: | ---: |
| Compute | 19,499.0 ms | 20,005.5 ms |
| Build | 4,144.4 ms | 4,193.9 ms |
| Fetch | 1.26 s | 1.00 s |
| Elapsed | 25.02 s | 25.26 s |
| Memory | 497.1 MB | 508.7 MB |
| Triangulation, excluding budget waits | 2,996.9 ms | 3,074.7 ms |
| Compute budget waits | 15,956.5 ms | 16,362.5 ms |

Both produced 12 chunks, six HTTP requests, 27,886 surface triangles, 3,098 blue
triangles, and 41 MeshParts (29 visuals / 12 colliders). Each visual/collision copy
contains 31,138 triangles, including the closed mesh. Approximately 82% of compute
wall time was budget waiting, not CPU execution. Non-wait triangulation work also
grew sharply versus 120 m; simply increasing the budget would trade responsiveness
for generation time rather than remove that work.

The optimization changes only irregular triangulation:

- `TriangulationIndex` keeps a per-chunk directed-edge adjacency map. Point location
  walks neighboring triangles from a recent face; cavity discovery visits connected
  neighbors using the existing exact incircle predicate.
- Only cavity faces are removed/replaced. Unaffected triangles are no longer
  scanned and copied into a fresh array for every inserted point.
- Monotonically assigned face IDs, sorted cavity traversal and ordered final output
  preserve the old triangle indices and their ordering, including cocircular ties.
  Point placement, boundary constraints, predicates, topology assertions and all
  triangle limits remain unchanged. No mesh-cache version change is needed.
- Index state belongs to a single build; checkpoints still honor cancellation and
  the existing 3 ms compute / 1.5 ms build-fetch budgets. No forced-yield policy,
  worker count, parallel execution mode, material grouping, water algorithm or
  HTTP contract is changed.

The offline 12-chunk 60 m comparison reduced incircle evaluations from 12,573,564
to 165,208 (about 98.7% fewer). Point-location orientation tests increased, but
the combined predicate count fell by about 91.2%. One local, non-yielding Lune run
measured 5,866.1 ms legacy versus 915.7 ms indexed triangulation, about 6.4x faster.
This measures triangulation only on the development machine: it does **not**
predict a 6.4x improvement in Roblox's full generation elapsed time.

Regression coverage compares every ordered triangle index against a frozen legacy
test fixture across 91 seed/density/coordinate, lattice, reversed-order and
clustered-point cases, plus the 12 benchmark chunks. Complete dry/lake meshes at
60/120/240 m must also match exactly, including normals, materials and closed
collision geometry. Cancellation and interleaved chunk builds are checked.

From the repository root, run the differential test and local microbenchmark:

```powershell
lune run tests/luau/triangulation_optimization.luau
```

An optional saved processor bundle path adds a full lake-snapshot comparison;
the legacy fixture is test-only and is excluded from the Rojo project.

### Completed published comparison

Both published 2 km / 60 m / Grouped runs passed with the same triangle/part counts:

| Metric | Optimized run 1 | Optimized run 2 |
| --- | ---: | ---: |
| Compute | 6,707.0 ms | 6,781.0 ms |
| Build | 4,311.4 ms | 4,430.1 ms |
| Fetch | 1.23 s | 1.40 s |
| Elapsed | 12.33 s | 12.71 s |
| Memory | 494.6 MB | 509.6 MB |
| Triangulation, excluding budget waits | 617.4 ms | 664.9 ms |

Mean compute fell about 66% and elapsed about 50%, with stable memory. This is the
Legacy baseline for [dual-channel coloring](DUAL_COLORING.md). The coloring feature
is a separate opt-in change requiring backend deployment; triangulation itself
required no Cloudflare redeployment or cache reset.
