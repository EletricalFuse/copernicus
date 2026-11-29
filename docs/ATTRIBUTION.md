# Attribution and asset notes

This page collects provenance already present in the workspace. The original
notices in code, manifests, and data remain authoritative for those files.

## Development bridge

The workspace began from
[boshyxd/robloxstudio-mcp](https://github.com/boshyxd/robloxstudio-mcp).
The inherited bridge is under `src/` and `studio-plugin/`; project-specific
benchmark and Studio integration work is retained alongside it.

The existing [MIT license](../LICENSE) and
[upstream README](upstream/README.md) are preserved. The inherited package metadata
still identifies the upstream tool and version; it is not a Copernicus release
version. This showcase is a standalone project snapshot, not an upstream MCP
server release.

## Geographic sources

| Material | Recorded provider and credit |
| --- | --- |
| Elevation | USGS 3DEP, or Copernicus GLO-30 Public, selected by the preparation provider. |
| Copernicus elevation | Produced using Copernicus WorldDEM-30 © DLR e.V. 2010–2014 and © Airbus Defence and Space GmbH 2014–2018, provided under COPERNICUS by the European Union and ESA; all rights reserved. This is the credit recorded by the provider code. |
| Land cover | ESA WorldCover 2021 v200. |
| Appearance imagery | ESA WorldCover Sentinel-2 2021 RGBNIR v200; the processor records resampling and color adjustment. |
| Lake, stream, and forest mapping | OpenStreetMap contributors; source layers retain their ODbL 1.0 attribution. |

Provider references retained by the project:

- [USGS 3DEP](https://www.usgs.gov/3d-elevation-program)
- [Copernicus GLO-30 Public dataset notes](https://copernicus-dem-30m.s3.amazonaws.com/readme.html)
- [ESA WorldCover data access and notices](https://esa-worldcover.org/en/data-access)
- [OpenStreetMap copyright and attribution](https://www.openstreetmap.org/copyright)

The appearance processor records: “© ESA WorldCover project 2021 / Contains
modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium;
resampled and color-adjusted; CC-BY 4.0.” Source snapshots and generated data retain
their own metadata and identities. The software's MIT notice does not relicense
these datasets.

## Foliage art and exports

The snapshot retains pine OBJ/MTL exports, associated textures, transform metadata,
and generated canopy geometry from the local project. The workspace does **not**
record the original artist, asset-page URL, or redistribution license for these
art files. They must not be described as newly authored or MIT-licensed assets on
the strength of the root software license.

Record their original source and applicable notice before public distribution.
They remain in the prepared local review snapshot so the proposed file selection
is complete and reviewable. The separately supplied `.rbxl` may preserve additional
authored Studio assets; its internal asset hierarchy has not been inventoried
during showcase preparation.

## Project identity

Copernicus is presented by [EletricalFuse](https://github.com/EletricalFuse) as an
independent Roblox terrain experiment. Data-provider names describe source inputs;
they do not imply affiliation or endorsement.
