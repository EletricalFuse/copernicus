# Snapshot status

Prepared for a public showcase on **November 29, 2026**. Development is paused.
This page describes the checked-in configuration and existing records; preparing
the showcase did not rerun Roblox sessions or validate the deployed backend.

## Selected scene

The startup path is `ServerScriptService/ServerMain.server.luau` →
`ReplicatedStorage/EarthShared/TestPresets.luau` → `GetStartup()`.

| Setting | Snapshot selection |
| --- | --- |
| Origin | 46.498 latitude, 7.727 longitude, Swiss Alps |
| Render radius | 20,000 m |
| Terrain mesh sample spacing | 60 m |
| Visual renderer | Grouped |
| Appearance | Dual land-cover materials and satellite-derived colors |
| Terrain execution | Actors, four workers |
| Water | Lakes and the bundled stream prototype |
| Foliage | Enabled, with regional mapped forest data |
| World data | Versioned worlds with pinned cached source identities |

Other presets remain in the source. The configuration requests data from an
external service; selecting a preset is not an offline demonstration of that
scene. Service availability was not checked during showcase preparation.

## Implemented areas

- Chunk planning, elevation sampling, grid and irregular terrain meshing, collision,
  cooperative compute/build budgets, and optional Actor workers.
- Material-grouped rendering and satellite-derived face colors.
- DEM-derived lake display levels, shorelines, islands, and terrain integration.
- Bundled Alps stream layers for staged regions, bounded ribbon meshes, and
  connected-network water color propagation.
- Deterministic forest placement, regional forest masks, grounding, visibility,
  pooling, and experimental canopy batching/streaming.
- An opt-in persistent foliage stress experiment with pause, resume, and cleanup.
- Backend preparation jobs, provider validation, immutable tile packs, cached
  manifests, and world revision handling.

## Limits of this snapshot

- There is no player-facing coordinate-selection flow or finished game loop.
- The repository includes eight [prototype screenshots](GALLERY.md) and a supplied
  [Studio place snapshot](../prototypePlace/prototypePlace.rbxl). The binary export
  has not been independently opened, inventoried, or compared with the text source
  during showcase preparation. A public playable demo is not included.
  `earth.project.json` leaves Models to existing Studio content; the binary place
  is a separate artifact. See [place notes](../prototypePlace/README.md).
- Original cloud storage, prepared remote datasets, and server-side credentials
  are external dependencies. The showcase does not grant access to them.
- The stream prototype uses bundled Alps layers; it is not arbitrary-location
  worldwide stream preparation.
- Lake water is a flat, collidable display surface. Swimming, depth, buoyancy,
  ocean generation, and independent water-level datum normalization are unfinished.
- Geographic coverage and preparation are bounded. Upstream download failures and
  missing data fail explicitly; they are not silently converted into ocean.
- Forest movement latency, canopy visual quality/flicker, client memory, and final
  published performance still need verification. The persistent stress experiment
  is not the default streaming policy.
- Some guides contain old local paths, service addresses, and stage-specific
  instructions. Read them as development records before attempting a setup.
- The inherited root package still references the locally absent
  `scripts/build-plugin.mjs` in `build:plugin`; `build:all` and `prepublishOnly`
  therefore are not complete release paths in this snapshot.

## Reading the evidence

The [material comparison](../tools/terrain/MATERIALS.md) records user-reported
published runs at a small lake milestone. The [world/foliage record](../tools/terrain/WORLDS_AND_FOLIAGE.md)
contains later source changes, local computations, and engine observations.

The [streaming assessment](../benchmark-results/20261009-175509-streaming-assessment.json)
and [persistent foliage assessment](../benchmark-results/20261009-202738-persistent-assessment.json)
mark their scope as functional validation in background-throttled Studio, with
`performanceComparable: false` and no visual validation. They support lifecycle
observations, not claims of production frame rate or memory savings.

Publication preparation checks the copied files and documentation. It does not
convert these historical results into a new end-to-end validation.
