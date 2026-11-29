# Copernicus

### Real-world terrain, rebuilt in Roblox

**A paused procedural Earth prototype by [EletricalFuse](https://github.com/EletricalFuse).**

Copernicus explores turning geographic data into a playable Roblox landscape:
mountains from elevation models, surface colors from satellite imagery, and lakes,
streams, and forests informed by OpenStreetMap.

The idea is to generate a region around a geographic coordinate, rather than keep
an entire planet loaded. This repository preserves the implementation, experiments,
and development records at the point the project was shelved.

![Generated mountain landscape with a blue lake and dense foreground forest](images/image1.png)

*A captured view of the prototype's terrain, water, and foliage. [View all eight screenshots](docs/GALLERY.md).*

> **Status: development paused / experimental showcase.** The current source selects
> a 20 km radius Alps test region. This is a source and Studio snapshot with external service
> and Studio asset dependencies; it is not a ready-to-play game download.

[Screenshots](#screenshots) · [Explore the code](#inside-the-repository) · [Current state](docs/PROJECT_STATUS.md) ·
[Technical records](#technical-records) · [Credits](docs/ATTRIBUTION.md)

[Open the Studio place snapshot](prototypePlace/prototypePlace.rbxl) ·
[Place-file notes](prototypePlace/README.md)

## Screenshots

![Long mountain valley with a winding watercourse and forested slopes](images/image2.png)

*A valley-scale view of the terrain mesh, water network, and mapped forest patches.*

![Pine trees distributed across a sloping hillside](images/image4.png)

*A closer view of the foliage and ground surface. These captures preserve the
prototype's visible state, including unfinished rendering details.*

[Browse the complete screenshot gallery](docs/GALLERY.md).

## What the prototype explores

| Area | Implementation in this snapshot |
| --- | --- |
| Geographic terrain | Chunked triangle meshes sampled from USGS 3DEP or Copernicus elevation data; grid and irregular triangulation. |
| Surface appearance | Land-cover materials and satellite-derived face colors, with separate visual meshes and terrain collision. |
| Lakes | OpenStreetMap shorelines, islands, and flat display levels derived from the same elevation snapshot. |
| Rivers and streams | Bundled Alps stream networks rendered as bounded ribbons, with colors propagated along connected water features. |
| Forests | Deterministic placement, mapped regional forest masks, grounding, culling, pooling, and experimental canopy meshes. |
| Data delivery | A Python GIS processor behind Cloudflare Workers, R2 storage, durable jobs, cached tile packs, and versioned world snapshots. |
| Development | Luau regression fixtures, backend tests, Studio benchmark tooling, and retained assessment reports. |

The source contains **2, 5, 10, and 20 km radius presets** and **60, 120, and
240 m terrain mesh spacing options**. The checked-in startup selects the 20 km
Alps region with 60 m spacing, Grouped materials, Dual appearance, lakes, streams,
regional foliage, and four Actor workers. These are configuration choices, not
claims that every combination is production-ready.

## How it fits together

```mermaid
flowchart TD
    A[Geographic coordinate and region preset] --> B[Cloudflare request and durable job]
    C[USGS or Copernicus elevation] --> D[Python GIS processor]
    E[WorldCover and Sentinel-2 appearance] --> D
    F[OpenStreetMap lakes] --> D
    B --> D
    D --> G[Validated manifests and tile packs in R2]
    G --> H[Roblox server: terrain meshes and world lifecycle]
    I[Bundled Alps stream and forest layers] --> H
    H --> J[Roblox client: foliage, canopy experiments, and diagnostics]
```

*Architecture schematic. The repository includes the Roblox source, both Cloudflare
backend stages, and a supplied Studio place snapshot.*

## A few recorded milestones

- Elevation-only generation was exercised through the staged 2–20 km regions.
- A published 2 km lake test compared Single and Grouped rendering; Grouped became
  the preferred renderer. The measurements and their scope are retained in the
  [material renderer record](tools/terrain/MATERIALS.md).
- The 20 km stream regression covered 384 terrain tiles. Its local computation
  results are documented in the [world and foliage record](tools/terrain/WORLDS_AND_FOLIAGE.md).
- A bounded foliage lifecycle experiment retained **14,035 crowns in 262 meshes**
  while paused during player displacement, then exercised resume and cleanup.
  The [assessment](benchmark-results/20261009-202738-persistent-assessment.json)
  explicitly records that this was background-throttled Studio validation without
  visual validation or a comparable performance measurement.

These records describe individual development stages. They do not establish final
frame rate, low memory use, a supported public service, or complete visual quality.
See [current state and limitations](docs/PROJECT_STATUS.md) for the remaining work.

## Inside the repository

| Location | What to look at |
| --- | --- |
| [`ReplicatedStorage/EarthShared`](ReplicatedStorage/EarthShared) | Configuration, presets, terrain geometry, water, and shared foliage logic. |
| [`ServerScriptService/EarthServer`](ServerScriptService/EarthServer) | Data providers, world generation, workers, and server lifecycle. |
| [`StarterPlayer/StarterPlayerScripts/EarthClient`](StarterPlayer/StarterPlayerScripts/EarthClient) | Client foliage, canopy batching, visibility, and debug controls. |
| [`ServerStorage/EarthData`](ServerStorage/EarthData) | Bundled fixtures and generated Alps stream modules. |
| [`tools/terrain`](tools/terrain) | Data preparation, local service, cloud backend, synchronization, and benchmark tools. |
| [`tools/terrain/ondemand`](tools/terrain/ondemand) | On-demand Cloudflare Worker, durable jobs, R2 integration, and Python GIS container. |
| [`tools/terrain/cloudflare`](tools/terrain/cloudflare) | Earlier static-assets elevation endpoint and export/deployment configuration. |
| [`prototypePlace`](prototypePlace) | The supplied `.rbxl` Studio snapshot and opening notes. |
| [`resources`](resources) | Geographic source snapshots, foliage exports, and the original concept document. |
| [`images`](images) | Eight original prototype screenshots, indexed in the [gallery](docs/GALLERY.md). |
| [`tests/luau`](tests/luau) | Focused Luau regression scripts and fixtures. |
| [`benchmark-results`](benchmark-results) | Raw development reports and scoped assessments. |
| [`src`](src) and [`studio-plugin`](studio-plugin) | The inherited Roblox Studio MCP bridge and project-specific development extensions. |

The [repository contents guide](docs/REPOSITORY_CONTENTS.md) explains the publication
selection and the files kept local.

## Exploring the project

Start with [`TestPresets.luau`](ReplicatedStorage/EarthShared/TestPresets.luau) and
the [current-state guide](docs/PROJECT_STATUS.md), then follow the server and client
entry points through [`earth.project.json`](earth.project.json).

For the authored Studio project, download
[`prototypePlace.rbxl`](prototypePlace/prototypePlace.rbxl) and open it in Roblox
Studio. This supplied export has not been independently opened or compared with
the text source during showcase preparation; see the [place notes](prototypePlace/README.md).

Running the complete scene requires Roblox Studio, the required mesh APIs and
asset access, and a configured data backend. The source project mapping preserves
an empty foliage Models folder; the binary place is a separate supplied artifact.
The backend implementation is included under `tools/terrain/ondemand`, alongside
the earlier static endpoint under `tools/terrain/cloudflare`. Credentials and
deployed cloud data are excluded. Existing service URLs and pinned dataset IDs
are historical configuration, not a guarantee of access to the original infrastructure.

The root Node package belongs to the development MCP bridge. `npm start` starts
that tool; it does not launch the terrain experience. Its original documentation
is preserved in [the upstream README](docs/upstream/README.md).

## Technical records

The detailed guides below preserve the development sequence. Statements such as
"current startup" refer to the stage when that guide was written; the checked-in
presets and [current-state guide](docs/PROJECT_STATUS.md) describe this snapshot.

- [Elevation generation and early benchmarks](tools/terrain/README.md)
- [Mesh resolution](tools/terrain/RESOLUTION.md)
- [Grouped materials](tools/terrain/MATERIALS.md)
- [Land-cover and satellite coloring](tools/terrain/DUAL_COLORING.md)
- [On-demand backend](tools/terrain/ondemand/README.md)
- [First lake milestone](tools/terrain/ondemand/WATER.md)
- [World revisions, streams, forests, and canopy experiments](tools/terrain/WORLDS_AND_FOLIAGE.md)
- [Earlier static elevation endpoint](tools/terrain/cloudflare/README.md)

## Credits and licensing

This workspace began from [boshyxd/robloxstudio-mcp](https://github.com/boshyxd/robloxstudio-mcp).
Its development bridge and original [MIT license](LICENSE) are preserved.
Geographic data and art have separate provenance; see [attribution and asset
notes](docs/ATTRIBUTION.md). The root software license does not replace the notices
attached to those materials.
