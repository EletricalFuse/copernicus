# Showcase publishing notes

Suggested repository: **EletricalFuse/copernicus**

Suggested description:

> A paused Roblox Earth terrain prototype: real elevation, satellite colors,
> mapped water and forests, and experimental foliage rendering.

Suggested topics: `roblox`, `luau`, `procedural-terrain`, `gis`, `terrain-generation`,
`openstreetmap`, `cloudflare-workers`.

## Prepare the separate folder

From the working project root, with Python 3.10 or later:

```powershell
python scripts/prepare_showcase.py
python scripts/prepare_showcase.py --check
```

The default output is `.publication/copernicus/`. The script refuses to overwrite
an existing output directory and never initializes Git, stages files, pushes, or
deploys infrastructure. To prepare a later revision, choose another empty output:

```powershell
python scripts/prepare_showcase.py --output .publication/copernicus-revision-2
python scripts/prepare_showcase.py --output .publication/copernicus-revision-2 --check
```

The schema-2 manifest records relative paths, sizes, and SHA-256 hashes without
embedding a local username or absolute source path. Known text formats are measured
and hashed after normalizing CRLF to LF, so Git's line-ending conversion does not
invalidate them. Binary files, including PNGs and the `.rbxl`, are hashed exactly.
`--check` also detects content changes to the selected working files since export.
The output's `.git` metadata is ignored by verification if Git is initialized later.

## Presentation review

The README features three of the eight original screenshots in `images/`, with
the full set in [the gallery](GALLERY.md). They show the prototype's actual visible
state. A short clip of generation or movement would complement them.

The foliage art exports have no recorded source/license in this workspace. Fill
in the [asset notes](ATTRIBUTION.md#foliage-art-and-exports) before public release,
or omit those art files and their derived geometry from the export selection and
document the missing dependency. This is a remaining provenance detail in the
prepared draft, not a claim that the files have a particular license.

## Studio place download

The supplied [`prototypePlace/prototypePlace.rbxl`](../prototypePlace/prototypePlace.rbxl)
is approximately 1.57 MiB and is included directly in the source snapshot. Its size
does not require Git LFS. The README links to the file and its [opening notes](../prototypePlace/README.md).
It is copied without modification; showcase preparation has not opened the binary
in Studio or compared its internal scripts with the readable source.

For a later GitHub Release, optionally attach the same file as
`Copernicus-Prototype.rbxl` for a convenient download. Keep the readable source in
the repository. The [GitHub release documentation](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases)
describes downloadable release assets.

Reopen the exported copy before describing it as a frozen landscape or offline
demo. Runtime-generated geometry is not assumed to be present merely because a
place file was saved. Roblox documents place exports in its
[place-file guide](https://create.roblox.com/docs/projects/place-files).

The Cloudflare implementation is already included under `tools/terrain/ondemand/`
and `tools/terrain/cloudflare/`. The place does not bundle the deployed service,
remote datasets, account permissions, or credentials. Record the scene's source
revision and required asset access when known, and retain existing asset notices.

## Later: create and push the repository

After reviewing the prepared snapshot, create an **empty** public repository named
`copernicus` under EletricalFuse on GitHub. Do not have GitHub add its own README,
license, or `.gitignore`; the prepared folder already includes them.

Run the following **inside the exported folder**, so the original working
repository and its upstream remote remain intact:

```powershell
Set-Location .publication/copernicus
git init -b main
git add --all
git diff --cached --stat
git commit -m "Preserve Copernicus terrain prototype showcase"
git remote add origin https://github.com/EletricalFuse/copernicus.git
git push -u origin main
```

The `Set-Location` line assumes you start in the working project root. These are
future publishing instructions; preparation does not execute them.

Set the repository description and topics, then consider pinning it on your
profile. Keep the paused-project notice visible. A later GitHub Release can
preserve this snapshot and, if available, a redistributable Studio place file.
