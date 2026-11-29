# Dual-channel coloring prototype

The terrain now has two independent appearance channels:

- **Material:** categorical land cover, with slope rules and the existing lake masks.
- **Color:** one satellite-derived RGB value for each triangle, shared by its three corners.

Thus a reddish mountainside can use the **Rock** material without being painted
uniform gray. Colors never choose materials or create additional material groups.
This is not a photographic texture, geology classifier, or a new geometry system.

## Safe rollout

The active preset remains **2 km Oeschinensee, 60 m, Grouped, lakes, 1x, Serial**.
`TestPresets.MaterialTest.AppearanceMode` is initially `"Legacy"`, so publishing
the Roblox changes before updating Cloudflare does not send an unsupported request.
The existing production URL and both secrets remain unchanged.

Run all commands below from `C:\Users\darkm\Documents\copernicus`.

### 1. Update the backend

Keep Docker Desktop running with Linux containers. Deploy the updated processor
**and** Worker using the existing project:

```powershell
npm.cmd --prefix tools/terrain/ondemand run deploy
```

No bucket, new account, imagery API key, or additional Cloudflare service is needed.
This deployment is **not** performed automatically by the coding agent.

### 2. Check the production snapshot

This is one command; keep the endpoint and its value on the same line. Enter the
existing production terrain key when prompted. The first successful request creates
one new, quota-counted appearance job; warm requests reuse the immutable result.

```powershell
python tools/terrain/ondemand/check_endpoint.py --endpoint https://copernicus-terrain-ondemand.darkm4tt3rl0v3r.workers.dev --latitude 46.498 --longitude 7.727 --radius 2000 --water Lakes --spacing 60 --appearance Dual
```

Expect `PASS 12 tiles / 4 packs`, `Appearance: Dual`, both source names, and coverage
percentages. A few missing imagery samples are allowed and reported, not painted
black. If deployment has not completed, leave Roblox on Legacy. If an earlier
attempt already cached a **Failed** job, fix the cause first, then repeat the same
command with `--retry-failed`; it consumes another admission. Ready jobs are not
refreshed, and old elevation/lake snapshots are not deleted.

For the local two-service setup instead, rebuild/restart the processor and Worker
as described in `ondemand/WATER.md`, then use:

```powershell
python tools/terrain/ondemand/check_endpoint.py --local-lake --spacing 60 --appearance Dual
```

### 3. Enable Roblox and benchmark

In `ReplicatedStorage/EarthShared/TestPresets.luau`, change only
`MaterialTest.AppearanceMode` from `"Legacy"` to `"Dual"`. Sync the modules and
publish Roblox after the endpoint check passes. Do not change radius, spacing,
steepness, budgets, seed, collision fidelity, or renderer for this comparison.
`Single` remains supported: it gets the same flat colors but cannot display
different Roblox materials within one MeshPart.

Run two **fresh published servers** against the warm snapshot and copy the full
summary/profiles. Check:

- 12 chunks, normally six warm HTTP requests (job, manifest, four packs).
- Unchanged lake outlines, solid blue water, seams, collision and responsiveness.
- Flat face colors without interpolated color gradients; new land-cover materials.
- `Appearance sampling`, coverage, imagery/palette/class-fallback face counts,
  download KiB, material-part counts, build/compute/elapsed, and memory.
- Material-part counts can increase when Snow/Sand appear. Triangle counts and
  geometry are unchanged **for identical elevation/lake data**. A newly prepared
  job may use newer upstream elevation/OSM data than the old Legacy snapshot.

The previous optimized **Legacy** 60 m published baseline averaged **6,744.0 ms
compute, 4,370.8 ms build, 12.52 s elapsed and 502.1 MB** over two runs. Those runs
had 27,886 surface triangles, 3,098 blue triangles, 31,138 triangles per complete
visual/collision copy, and 41 MeshParts (29 visuals, 12 colliders). Compare warm
rendering separately from the first source-preparation delay. The printed source
preparation time is stored snapshot provenance, not a new charge on every warm run.

Rollback is simply `AppearanceMode = "Legacy"` and republish; keep the backend
deployment and caches. Dual is initially restricted to **2 km** in both services.

## Data, appearance rules and limitations

The fixed sources are [ESA WorldCover 2021 v200 land cover](https://esa-worldcover.org/en/data-access)
and the [2021 Sentinel-2 annual RGBNIR composite](https://registry.opendata.aws/esa-worldcover-vito-composites/).
They are public COG rasters under CC-BY 4.0. Both are dated products, not live
imagery. Seasonal snow, cloud remnants and baked-in shadows can affect colors;
real geology colors are not guaranteed to survive source resolution, compositing
or illumination. No Google Earth images are scraped.

- The processor reads bounded regional windows, resamples categorical classes
  with **area mode** and RGB reflectance with **area average** onto the DEM grid.
  Native imagery detail does not add vertices. No full global raster is downloaded.
- The actual RGBNIR COG metadata identifies bands **1/2/3 as red/green/blue**.
  NIR is ignored. RGB uses one global fixed display transform: raw reflectance
  divided by 3500, clipped to 0..1, gamma 2.2, rounded to RGB8. No per-tile contrast
  normalization, randomness, or session-dependent color variation is applied.
- Roblox samples each triangle's centroid: nearest categorical sample, bilinear
  RGB. One deduplicated EditableMesh color ID is assigned to all three face corners.
  The normal/shading option is unchanged. Roblox material textures and lighting
  still influence the final rendered appearance.
- Snow/ice class 70 maps to Snow; built-up 50 to Rock; vegetation classes to Grass
  unless steep enough for Rock. Bare/sparse class 60 uses Sand on gentle terrain
  and Rock otherwise. This is deliberately a small editable heuristic, not a
  claim that WorldCover distinguishes sand from every exposed rock type.
- Existing lake masks override both channels and remain blue, flat and walkable.
  Class 80 outside those masks does **not** flatten geometry or add water material;
  it uses the elevation/slope material fallback. Ocean/river support is not added.
- Class 0 uses elevation/slope fallback; missing RGB uses the selected material's
  palette. Missing imagery in any positively weighted neighbor makes that face
  use the palette instead of blending through invalid black pixels. Fallback
  counts are logged separately. Entirely unavailable channels or download failures
  fail preparation visibly rather than permanently caching an outage as success.
- Attribution remains visible independently of F8/debug settings and remains with
  retained terrain when a replacement fails. Both source grids, validity counts,
  hashes, retrieval time and processing method are recorded with the snapshot.

A bounded live Oeschinensee source probe at 60 m returned **100% land-cover and
97.6% RGB grid coverage**, with about **6.9 s** appearance preparation locally.
This is not a Cloudflare container timing or a published Roblox benchmark.

## Modules and contract

- `processor/appearance.py`: public raster paths, bounded reads, resampling and tone mapping.
- `AppearanceRules.luau`: semantic material mapping and missing-imagery palette.
- `SurfaceAppearance.luau`: deterministic face sampling, counters; no geometry edits.
- `AppearanceData.luau` and Worker `src/appearance.js`: snapshot/grid validation.
- `MeshBuilder.luau` / `MaterialGroups.luau`: preserve face RGB while grouping by
  **material only**, with the existing shared full-chunk collider.

The opt-in request adds `AppearanceMode: "Dual"` and uses pipeline
`earth-appearance-v1`. Omission keeps the previous pipelines and job IDs unchanged.
`Manifest.Appearance` carries provenance; each packed `Grid.Appearance` contains
aligned `Classes` and packed `Rgb` arrays. Invalid samples are explicitly `0` and
`-1`, respectively. These channels travel with existing packs, not extra Roblox
HTTP requests. The Worker validates dimensions, values and matching adjacent halos
before its existing manifest-last publication. Mesh-cache keys isolate appearance
rules; immutable dataset IDs pin both channels for all players/sessions.

Offline checks from the repository root:

```powershell
.\tmp\terrain-venv\Scripts\python.exe -m unittest discover -s tools/terrain/ondemand/processor
npm.cmd --prefix tools/terrain/ondemand test
lune run tests/luau/appearance.luau
lune run tests/luau/material_rendering.luau
lune run tests/luau/elevation_service.luau
```

The appearance test can also take a saved processor bundle path, comparing every
mesh with Legacy using the **same** elevation/water snapshot. Geometry, normals,
indices, water masks and closed collision meshes must match exactly.
