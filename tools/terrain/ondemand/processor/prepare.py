import json
import sys

import contract
import providers


def prepare(document, adapters=None, water_payload=None, appearance_reader=None):
    request = contract.validate(document)
    samples, provenance = providers.select(request, adapters)
    extent = contract.extent(request)
    spacing = contract.spacing(request)
    width = contract.CHUNK // spacing + 3
    tiles = contract.plan(request["RadiusMeters"])
    manifest = {
        "Version": 2, "Pipeline": contract.pipeline(request), "Request": request,
        "Name": f"{request['LatitudeE6'] / 1e6:.6f}, {request['LongitudeE6'] / 1e6:.6f}",
        "Latitude": request["LatitudeE6"] / 1e6, "Longitude": request["LongitudeE6"] / 1e6,
        "RadiusMeters": request["RadiusMeters"], "ChunkSizeMeters": contract.CHUNK, "Spacing": spacing,
        "MinX": -extent, "MinZ": -extent, "MaxX": extent, "MaxZ": extent,
        "MinElevation": float(samples.min()), "MaxElevation": float(samples.max()), "TileCount": len(tiles),
        "ElevationUnits": "meters", "Projection": "Local spherical equirectangular, X east / Z south",
        "SampleSha256": contract.digest(samples.tolist()), **provenance,
    }
    if request.get("WaterMode") == "Lakes":
        import water
        manifest["Water"] = water.prepare(request, samples, manifest["VerticalDatum"], water_payload)
        manifest["Attribution"] += "; " + water.ATTRIBUTION
    if request.get("AppearanceMode") == "Dual":
        import appearance
        classes, colors, manifest["Appearance"] = appearance.prepare(request, appearance_reader or appearance.read_channel)
    manifest["Id"] = contract.digest(manifest)
    packs = {}
    for column, row in tiles:
        start_column = (column * contract.CHUNK + extent) // spacing
        start_row = (row * contract.CHUNK + extent) // spacing
        values = samples[start_row:start_row + width, start_column:start_column + width].reshape(-1).tolist()
        grid = {
            "Id": manifest["Id"], "Name": manifest["Name"], "Attribution": manifest["Attribution"],
            "Latitude": manifest["Latitude"], "Longitude": manifest["Longitude"],
            "MinX": column * contract.CHUNK - spacing, "MinZ": row * contract.CHUNK - spacing,
            "Spacing": spacing, "Width": width, "Height": width,
            "MinElevation": min(values), "MaxElevation": max(values), "Heights": values,
        }
        if request.get("AppearanceMode") == "Dual":
            window = (slice(start_row, start_row + width), slice(start_column, start_column + width))
            grid["Appearance"] = {"Classes": classes[window].reshape(-1).tolist(), "Rgb": colors[window].reshape(-1).tolist()}
        pack_column, pack_row = column // 2, row // 2
        path = f"packs/2/{pack_column}/{pack_row}.json"
        pack = packs.setdefault(path, {
            "Version": 1, "Id": manifest["Id"], "Size": 2, "Column": pack_column, "Row": pack_row, "Tiles": [],
        })
        pack["Tiles"].append({"Column": column, "Row": row, "Grid": grid})
    return {"Manifest": manifest, "Packs": packs}


if __name__ == "__main__":
    try:
        result = prepare(json.loads(sys.stdin.buffer.read(2049)))
        sys.stdout.buffer.write(contract.encode(result))
    except providers.ProviderError as error:
        print(f"Preparation failed: {type(error).__name__}: {error}", file=sys.stderr)
        sys.exit(2)
    except Exception as error:
        print(f"Preparation failed: {type(error).__name__}: {error}", file=sys.stderr)
        sys.exit(1)
