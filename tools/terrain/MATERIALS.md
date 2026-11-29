# Preferred material renderer: 2 km Oeschinensee

This milestone tests **Roblox material grouping**, not new geographic data.
It uses the same elevation, lake masks, colors, shoreline transition and chunk
geometry as the working lake prototype. These results measured rendering overhead
in isolation. Actual land-cover and satellite RGB providers are now available as
the separate opt-in [dual-channel coloring prototype](DUAL_COLORING.md), which
requires backend deployment before enabling. The published-server renderer A/B
test is complete: the user prefers Grouped's appearance, reports no frame drops
or stuttering while generating/moving, and finds collision identical to Single.
Grouped is now the preferred default; Single remains an explicit generation option.

The renderer choice alone needs no Worker/Container deployment, secret rotation,
new API key, or new HTTP payload. Keep the existing working HTTPS endpoint and
server-side secret.

## Two render modes

`Config.RenderMode` accepts:

- `Single`: the existing one visible, collidable SmoothPlastic MeshPart per
  chunk, using the existing vertex/face colors. This is the lower-overhead option
  and historical benchmark baseline.
- `Grouped`: one invisible, queryable collider built from the **unchanged whole
  chunk mesh**, plus one non-colliding visual MeshPart per represented surface
  type. Each visual group gets its mapped Roblox material and retains its colors.
  We group triangles, not individual parts per triangle. No empty groups are built.
  This is the preferred default in `Config.Resolve()` and new on-demand presets.

## Selecting a renderer

- The current startup selection is `TestPresets.MaterialTest.RenderMode = "Grouped"`.
  Set it to `"Single"` to choose the secondary renderer for that generation preset.
- Server-side generation settings accept `RenderMode = "Single"` or `"Grouped"`;
  an explicit choice overrides the default without changing other settings. The
  existing server-only `EarthRuntime.Regenerate` BindableEvent accepts the same
  override. A later call without the override uses the world's initial settings.
- `TestPresets.GetMaterials()` and `GetOnDemand(...)` prefer Grouped; both accept an
  explicit render mode (`GetOnDemand` takes it as its sixth argument).
- Historical Rainier presets from `TestPresets.Get(...)` and the saved 20 km Alps
  `OnDemand` startup preset explicitly retain Single. This preserves their
  measured baseline and avoids exceeding the unchanged triangle budget.

This is a **whole-world generation choice**, not a per-player graphics switch.
No player-facing generation menu or new client-to-server remote is added here;
the eventual menu can expose these two existing options through validated
server-side generation settings.

## Published-server results

User-reported runs at 2 km, 1x steepness, Default collision, with the same warm
Copernicus lake snapshot and six requests each:

| Mode / run | Compute | Build | Fetch | Elapsed | Server memory | MeshParts |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Single 18:49:16 | 1066.9 ms | 697.4 ms | 0.77 s | 2.67 s | 469.3 MB | 12 |
| Single 18:50:09 | 1088.0 ms | 682.7 ms | 0.80 s | 2.73 s | 470.8 MB | 12 |
| Grouped 18:51:32 | 1096.9 ms | 1860.5 ms | 0.78 s | 3.83 s | 469.0 MB | 41 |
| Grouped 18:52:17 | 987.2 ms | 1810.5 ms | 0.85 s | 3.78 s | 473.2 MB | 41 |

Mean Build increased from 690.05 ms to 1835.5 ms (2.66x); mean Elapsed increased
from 2.70 s to 3.805 s (+1.105 s, about 41%). Group partitioning averaged only
6.9 ms. Additional Bake and MeshPart/collision phase wall time accounts for about
87% of the added Build time. These phase measurements are not CPU measurements.
Mean server memory was 470.05 MB versus 471.1 MB; the small sample and run-to-run
variation do not establish exact incremental memory usage or client GPU cost.

Both modes retained 12 chunks, 8312 surface triangles and 1560 blue triangles.
Grouped produced 29 visual parts (12 Grass, 12 Rock, 5 Water) and 12 colliders.
The user explicitly accepts the visual result and observed responsiveness and
collision behavior. This establishes the preferred mode for the current 2 km
prototype, not performance validation at larger radii or on all client devices.

## Surface rules

Current surface/material mappings:

| Surface type | Roblox material | Current selection |
| --- | --- | --- |
| Grass | Grass | Illustrative fallback, not measured vegetation |
| Rock | Rock | DEM-normal slope threshold; also chunk walls/bottoms |
| Snow | Snow | Existing elevation threshold on non-rock ground |
| Water | SmoothPlastic | Actual lake mask, retaining the opaque blue color |
| Sand | Sand | Mapping reserved for future classification; not inferred yet |

Land faces use mean elevation and mean DEM-normal Y of their three vertices for
the existing elevation/slope rules. Steepness changes rendering, not classification.
Water tags come from the lake refinement labels, not an RGB guess. The numerical
mesh carries `FaceSurfaces` independently of `Colors`/`FaceColors`, so a future
red-tinted rock can still use Rock. Colors and per-face hard normals are preserved;
built-in material textures may look busier than SmoothPlastic. That is part of the
visual evaluation, not a change to geometry smoothing.

The new geometry cache schema is `mesh-v6`. Switching render mode does not change
the geometry cache key or the backend region identity.

## Collision and ownership

In Grouped mode, visible parts have `CanCollide = false`, `CanTouch = false`, and
`CanQuery = false`. Only the existing whole-chunk collider participates in physics
and raycasts; its collision fidelity, closed geometry and placement are unchanged.
This avoids splitting collision along material boundaries and keeps lakes solid
and walkable. The hidden collider does not cast shadows.

**There is no per-material friction or automatic Rock/Sand raycast result in this
prototype.** Raycasts hit the SmoothPlastic collider. Later gameplay/foliage systems
must use surface metadata rather than the collider's material to identify ground.

Visual parts use Box collision fidelity during creation, but remain non-colliding
and non-queryable. Roblox still creates their MeshParts; disabling collision does
not remove all baking/creation overhead. The visible mesh and invisible collider
also duplicate geometry storage. This is an intentional, conservative benchmark,
not a claim that grouping is free or that this is the final optimization.
The existing `MaxTriangles` limit counts both copies in Grouped mode, including
actual shoreline refinement. At the default 120 m HTTP mesh resolution this intentionally
blocks a 20 km grouped run under the current 300,000-triangle ceiling. Do not
raise that ceiling merely to bypass the guard; measure smaller regions first.
The optional [resolution setting](RESOLUTION.md) adjusts mesh density without
changing material grouping or these safety limits.

Each grouped chunk is an owned Model, staged privately until all its children are
ready. Failure or cancellation destroys the entire pending chunk and temporary
EditableMeshes. Existing generation replacement/destruction owns those models
recursively. Other systems' instances and MaterialService settings are untouched.

## Repeat the benchmark

The current startup preset is `TestPresets.MaterialTest`, which takes priority
over `WaterTest` and `OnDemand`. It starts with:

```luau
MaterialTest = table.freeze({
    Enabled    = true,
    RenderMode = "Grouped",
}),
```

1. Set `MaterialTest.RenderMode` to `"Single"`, sync and publish. Collect
   **two fresh published-server runs**, preferably with the already warm region.
2. In `ReplicatedStorage/EarthShared/TestPresets.luau`, change only
   `MaterialTest.RenderMode` to `"Grouped"`. Sync/publish and collect two more
   fresh published-server runs with the same device and graphics settings.
3. Send the completion summaries and both build/compute profiles. Walk the same
   shoreline and chunk seams; report new gaps, flicker, offset visual pieces,
   collision changes, texture problems, frame drops or generation hitches.
4. Compare Build and its Bake/MeshPart phases first, alongside new part counts and
   collider/separate-visual build times. Also compare Elapsed, Fetch, Compute,
   server memory and observed client responsiveness. HTTP timing varies; do not
   attribute an Elapsed difference entirely to materials. Server memory does not
   measure client render/GPU cost; record client FPS/memory if available.

Both variants use 2 km, 46.498/7.727, 1x steepness, 0.2 studs/meter, 120 m sampling,
120 m shore transition, irregular meshing, Serial execution, Default collision,
3 ms compute / 1.5 ms build/fetch budgets, and both profilers enabled.
The endpoint/origin come from `WaterTest`; the radius is pinned to 2 km.
Do not change steepness, radius, seed, collision mode, or scale between A/B runs.
Use fresh servers rather than in-session regeneration, which may hit the local
geometry cache and distort comparisons. No automatic paid cloud jobs are started
by the offline tests.

For the same cached lake snapshot, both variants should retain **12 chunks,
8,312 surface triangles and 1,560 blue triangles**. A warm HTTP run normally uses
6 requests. Grouped mode adds MeshParts, not new geographic surface triangles.
There are still 12 colliders; visual part count depends on represented surface
types in each chunk. Single mode reports 12 MeshParts: those same 12 parts count
as both visuals and colliders, so do not add those two role counts together.
Likewise, Single's visual/collision triangle counts describe the same mesh rather
than two copies. `EarthStatus.TotalTriangles` continues to count the geographic
chunk mesh including its walls/bottoms; the `Render*` counters expose render copies.

The `[Earth] Renderer` summary prints:

- Actual unique MeshParts, visual parts and colliders.
- Visual and collision triangle counts separately, including walls/bottoms.
- Collider-build and separate-visual-build wall times, including their waits.
- Visual part counts for each named surface type.

`Material grouping` in the build profile measures partitioning excluding budget
waits. All creation phases sum across the collider and visual groups. The new
wall-time subtotals are **inside Build**, not additional time to add to Elapsed.
Single's collider time includes its visible mesh construction; it has no separate
visual build. `EarthStatus.Render*` attributes reset per generation and count only
successfully published chunks, even if a later chunk fails. Console diagnostic
lines in the new renderer section stay short enough to copy.

The published 2 km comparison passed as recorded above. Lune mocks additionally
validate structure and transformations, not actual baking, physics, GPU cost or
material appearance. Larger Grouped regions still need separate validation.
Use `"Single"` for the lower-overhead renderer; set
`MaterialTest.Enabled = false` to resume the previous startup preset selection.

## Editing and extending

| Module | Responsibility |
| --- | --- |
| `EarthShared/SurfaceRules` | Current illustrative classification and color palette |
| `EarthShared/MeshAssembly` | Independent per-face surface tags on the numerical mesh |
| `EarthShared/MaterialRules` | Stable group order and editable surface-to-material mapping |
| `EarthShared/MaterialGroups` | Pure, cancellable partitioning with compact vertices/bounds |
| `EarthServer/MeshBuilder` | One mesh bake, with optional non-colliding visual options |
| `EarthServer/ChunkBuilder` | Switchable renderer, unchanged collider, owned chunk assembly |
| `EarthServer/RenderMetrics` | Generation-local counts and benchmark summary |

Future land-cover data can replace the illustrative classification and imagery
can influence colors without changing renderer ownership or material grouping.
No per-triangle textures, texture atlas, foliage, swimming or new water types are
included in this test.

## Offline verification

Run from the repository root:

```powershell
lune run tests/luau/material_rendering.luau
lune run tests/luau/mesh_shading.luau
lune run tests/luau/build_profile.luau
lune run tests/luau/world_lifecycle.luau
lune run tests/luau/water.luau
```

Coverage includes semantic tags, partitioning independent of colors, compact
subset bounds, off-center planar water, world positions at 1x/2x, hard/smooth
normals, collider geometry/options, disabled visual collision/query, recursive
ownership, failure/cancellation cleanup, metric forwarding/reset and lake topology.

Local verification passed all ten terrain-related Luau suites (material rendering,
mesh shading, build profile, compute profile, world lifecycle, terrain, irregular
terrain, water, water credit and elevation service). The terrain suite also compiled
all 42 prototype Luau files. A Rojo 7.4.4 build of `earth.project.json` succeeded.
These are offline regression/build results, not published-server benchmark timings.
