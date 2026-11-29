import argparse
import hashlib
import json
from pathlib import Path

import tile_service


DEFAULT_OUTPUT = tile_service.fetch_dem.ROOT / "dist" / "earth-cloudflare-packs"
CONFIG_DIRECTORY = Path(__file__).resolve().parent / "cloudflare"
MAX_RESPONSE_BYTES = 1048576


def build_bundle(cache):
    files = {}
    regions = []

    def document(path, value):
        payload = tile_service.encode(value)
        if len(payload) > MAX_RESPONSE_BYTES:
            raise ValueError(f"Response exceeds the Roblox payload budget: {path}")
        files[f"assets/{path}"] = payload

    store = tile_service.RegionStore(cache, offline=True)
    try:
        for radius in tile_service.STAGES:
            region = store.get(radius).result()
            prefix = f"v1/rainier/{radius}"
            document(f"{prefix}/manifest.json", region.manifest)
            for column, row in sorted(region.tiles):
                document(f"{prefix}/{region.manifest['Id']}/{column}/{row}.json", region.tile(column, row))
            packs = sorted({(column // 2, row // 2) for column, row in region.tiles})
            for column, row in packs:
                document(f"{prefix}/{region.manifest['Id']}/packs/2/{column}/{row}.json", region.pack(column, row))
            regions.append({
                "RadiusMeters": radius,
                "DatasetId": region.manifest["Id"],
                "TileCount": len(region.tiles),
                "PackCount": len(packs),
                "SourceSha256": region.manifest["SourceSha256"],
            })
    finally:
        store.close()

    document("health", {"Service": "earth-elevation-v1", "Stages": tile_service.STAGES})
    files["assets/_headers"] = (CONFIG_DIRECTORY / "headers.txt").read_text(encoding="utf-8").encode("utf-8")
    inventory = {
        "Version": 1,
        "Regions": regions,
        "ResponseCount": len(files) - 1,
        "ResponseBytes": sum(len(payload) for path, payload in files.items() if path != "assets/_headers"),
        "Files": {
            path: {"Bytes": len(payload), "Sha256": hashlib.sha256(payload).hexdigest()}
            for path, payload in sorted(files.items())
        },
    }
    files["inventory.json"] = tile_service.encode(inventory)
    return files, inventory


def verify_bundle(output, files):
    if not output.is_dir():
        raise ValueError("Export is missing; run the exporter before checking or deploying")
    actual = set()
    for path in output.rglob("*"):
        if path.is_symlink() or getattr(path, "is_junction", lambda: False)():
            raise ValueError(f"Links are not allowed inside the export: {path}")
        if path.is_file():
            actual.add(path.relative_to(output).as_posix())
    if actual != set(files):
        raise ValueError("Export contains missing or unexpected files; use a fresh output directory")
    for relative, payload in files.items():
        if (output / relative).read_bytes() != payload:
            raise ValueError(f"Export differs from the validated cache: {relative}; use a fresh output directory")


def export_bundle(cache=tile_service.DEFAULT_CACHE, output=DEFAULT_OUTPUT, check=False):
    output = Path(output).absolute()
    for parent in (output, *output.parents):
        if parent.is_symlink() or getattr(parent, "is_junction", lambda: False)():
            raise ValueError("Export paths must not pass through symbolic links or junctions")
    files, inventory = build_bundle(cache)
    if check or output.exists():
        verify_bundle(output, files)
        return inventory
    output.mkdir(parents=True, exist_ok=False)
    for relative, payload in files.items():
        destination = output / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(payload)
    verify_bundle(output, files)
    return inventory


def main():
    parser = argparse.ArgumentParser(description="Export validated cached Rainier tiles for Cloudflare; never downloads or deploys")
    parser.add_argument("--cache", type=Path, default=tile_service.DEFAULT_CACHE)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--check", action="store_true", help="Verify the existing export without writing files")
    arguments = parser.parse_args()
    try:
        inventory = export_bundle(arguments.cache, arguments.output, arguments.check)
    except (OSError, ValueError, KeyError) as error:
        parser.exit(1, f"Export failed: {error}\n")
    print(json.dumps({
        "Output": str(arguments.output.resolve()),
        "ResponseCount": inventory["ResponseCount"],
        "ResponseBytes": inventory["ResponseBytes"],
        "Regions": inventory["Regions"],
    }, indent=2))


if __name__ == "__main__":
    main()
