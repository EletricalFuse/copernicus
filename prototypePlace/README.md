# Studio prototype snapshot

[`prototypePlace.rbxl`](prototypePlace.rbxl) is the supplied Roblox Studio place
export, preserved alongside the readable [project source](../README.md).

Download the binary file from GitHub and open the local copy in Roblox Studio.
The file is approximately 1.57 MiB, so it is included directly in the repository.
The showcase exporter copies it without modification and records its SHA-256 hash.

This is an additional project artifact. It has not been independently opened in
Studio, inventoried, or compared with the text source during showcase preparation.
The selected preset described in the main README refers to `TestPresets.luau` in
the readable source, rather than a verified configuration inside this export.

## Backend and assets

The geographic generation path in the source depends on a configured data service
and server-side authentication. The implementation is included:

- [On-demand Worker and setup records](../tools/terrain/ondemand/README.md)
- [Python GIS processor](../tools/terrain/ondemand/processor)
- [Earlier static elevation endpoint](../tools/terrain/cloudflare/README.md)

The repository does not supply production credentials, deployed R2 contents, or
access to the original Cloudflare account. Referenced Roblox meshes and textures
may also require appropriate asset access. Opening a place does not establish
that all those dependencies are available to another account.

Reopening this export is the next way to establish which authored scene objects
it retains and whether any generated landscape is present. Until then, it should
be described as a Studio project snapshot rather than a verified offline demo.
See [current status](../docs/PROJECT_STATUS.md) and [asset credits](../docs/ATTRIBUTION.md).
