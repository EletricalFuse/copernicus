# What is included

The showcase is a separate snapshot assembled by
[`scripts/prepare_showcase.py`](../scripts/prepare_showcase.py). It copies current
working files, including the terrain code that has not yet been committed to the
original Git repository. It does not copy the original `.git` history.

## Published selection

| Path | Reason for inclusion |
| --- | --- |
| `README.md`, `LICENSE`, `.gitignore`, `.gitattributes` | Project entry point, existing software notice, and repository hygiene. |
| `docs/` | Current status, attribution, content selection, publishing notes, and preserved upstream documentation. |
| `ReplicatedStorage/` | Shared terrain/water/foliage logic and exported canopy geometry. |
| `ServerScriptService/` | Roblox terrain server, providers, and lifecycle. |
| `ServerStorage/` | Fixture data and generated stream layers required by the source. |
| `StarterPlayer/` | Client sources used by the project mapping. |
| `StarterPlayerScripts/` | Retained alternate Studio-sync client source tree; not a second entry point in `earth.project.json`. |
| `resources/` | Geographic source snapshots, foliage exports/textures, and original concept notes. |
| `images/` | Eight original prototype screenshots used by the README and gallery. |
| `prototypePlace/` | Supplied `prototypePlace.rbxl` Studio snapshot and opening notes. |
| `tools/terrain/` | Local/backend code, Docker configuration, cloud configuration, generators, and focused tests. |
| `tests/` | Luau regressions and fixtures. |
| `benchmark-results/` | Recorded observations and their explicit limitations. |
| `src/`, `studio-plugin/` | Inherited MCP development tooling and project extensions. |
| Root Node/TypeScript configuration and lockfile | Dependencies and configuration for that development tooling. |
| `earth.project.json`, `aftman.toml` | Roblox source mapping and the pinned Luau test runner. |
| `scripts/prepare_showcase.py` | Repeatable snapshot preparation and integrity checking. |
| `SHOWCASE_MANIFEST.json` | Included paths, canonical sizes, and SHA-256 hashes; text uses LF-normalized bytes, binaries use their exact bytes. |

Generated Luau stream/forest data is included because the current project refers
to it. The archived geographic source JSON is also included so those layers can be
inspected alongside their inputs. Local build outputs and cloud caches are separate.

Both Cloudflare stages are included: `tools/terrain/ondemand/` contains the Worker
handler, durable job coordinator, world revisions, Python GIS processor, Dockerfile,
Wrangler configuration, dependency lockfile, and tests; `tools/terrain/cloudflare/`
contains the earlier static-assets endpoint configuration and guides. This retains
the backend implementation without exporting credentials or deployed R2 datasets.

`docs/forum-post.md` is the original MCP bridge announcement, not a Copernicus
feature description. `docs/upstream/README.md` preserves the previous root README.

## Kept local

- Git metadata, agent configuration, and `latest-codex-transcript.txt`.
- `.env` variants, `.dev.vars`, secret directories, and private-key files.
- `node_modules`, Python environments, bytecode, Wrangler state, logs, and coverage.
- `dist`, temporary output, and the `.publication` export directory itself.
- `reference/VehicleRegistry`, which contains unrelated aircraft reference code.
- Empty folders, which do not form part of a Git source snapshot.

The exporter uses explicit allowed roots and filters private/generated paths.
Its integrity check verifies the entire output file set against the manifest and
the current selected source files, rejects large files and known credential
formats, and checks local Markdown link destinations.
Known text formats use LF-normalized bytes for manifest sizes and hashes, so normal
Git line-ending conversion does not create false mismatches after a clone.
The `.rbxl` is copied byte-for-byte and hash-checked as a binary artifact; this
verification does not decode its internal scripts or certify its runtime behavior.

## Outside the snapshot

Prepared data stored in the original Cloudflare account, account permissions, and
server secrets remain outside the snapshot. The supplied binary place may preserve
additional Studio content, but its contents have not been independently inventoried.
Foliage OBJ/texture exports and `CanopyGeometry.luau` are also preserved. See
[attribution notes](ATTRIBUTION.md) for their recorded provenance status.
