import argparse
import datetime
import hashlib
import json
import math
from pathlib import Path
import struct
import urllib.parse
import urllib.request


ROOT = Path(__file__).resolve().parents[2]
SERVICE = "https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer"
LATITUDE = 46.8523
LONGITUDE = -121.7603
RADIUS_METERS = 960
SPACING_METERS = 30
EARTH_RADIUS_METERS = 6378137


def read_float_tiff(payload):
    if payload[:2] not in (b"II", b"MM"):
        raise ValueError("Expected a TIFF elevation response")
    endian = "<" if payload[:2] == b"II" else ">"
    if struct.unpack_from(endian + "H", payload, 2)[0] != 42:
        raise ValueError("Only classic TIFF is supported")
    directory = struct.unpack_from(endian + "I", payload, 4)[0]
    count = struct.unpack_from(endian + "H", payload, directory)[0]
    tags = {}
    formats = {3: ("H", 2), 4: ("I", 4), 12: ("d", 8)}
    for entry_index in range(count):
        offset = directory + 2 + entry_index * 12
        tag, field_type, length = struct.unpack_from(endian + "HHI", payload, offset)
        if field_type not in formats:
            continue
        code, size = formats[field_type]
        data_offset = offset + 8
        if length * size > 4:
            data_offset = struct.unpack_from(endian + "I", payload, data_offset)[0]
        tags[tag] = struct.unpack_from(endian + str(length) + code, payload, data_offset)
    for tag, expected in ((258, 32), (259, 1), (277, 1), (339, 3)):
        if tags.get(tag, (None,))[0] != expected:
            raise ValueError(f"Expected uncompressed single-band float32 TIFF: tag {tag}")
    if tags.get(274, (1,))[0] != 1:
        raise ValueError("Expected top-left TIFF orientation")
    width, height = tags[256][0], tags[257][0]
    if 273 in tags:
        pixels = b"".join(
            payload[offset:offset + size]
            for offset, size in zip(tags[273], tags[279], strict=True)
        )
    elif 324 in tags:
        tile_width, tile_height = tags[322][0], tags[323][0]
        tiles_across = math.ceil(width / tile_width)
        pixels = bytearray(width * height * 4)
        for tile_index, offset in enumerate(tags[324]):
            start_column = tile_index % tiles_across * tile_width
            start_row = tile_index // tiles_across * tile_height
            row_bytes = min(tile_width, width - start_column) * 4
            for row in range(min(tile_height, height - start_row)):
                source_offset = offset + row * tile_width * 4
                destination_offset = ((start_row + row) * width + start_column) * 4
                pixels[destination_offset:destination_offset + row_bytes] = payload[source_offset:source_offset + row_bytes]
    else:
        raise ValueError("TIFF has no strips or tiles")
    if len(pixels) != width * height * 4:
        raise ValueError("Unexpected elevation payload length")
    values = list(struct.unpack(endian + str(width * height) + "f", pixels))
    if not all(math.isfinite(value) and -500 < value < 9000 for value in values):
        raise ValueError("DEM contains missing or invalid elevation samples")
    return width, height, values


def download(latitude, longitude, radius_meters, spacing_meters):
    sample_count = radius_meters * 2 // spacing_meters + 1
    padded_radius = radius_meters + spacing_meters / 2
    latitude_delta = math.degrees(padded_radius / EARTH_RADIUS_METERS)
    longitude_delta = latitude_delta / math.cos(math.radians(latitude))
    bounds = [longitude - longitude_delta, latitude - latitude_delta,
              longitude + longitude_delta, latitude + latitude_delta]
    parameters = {
        "f": "json", "bbox": ",".join(map(str, bounds)),
        "bboxSR": "4326", "imageSR": "4326",
        "size": f"{sample_count},{sample_count}",
        "format": "tiff", "pixelType": "F32", "compression": "None",
        "interpolation": "RSP_BilinearInterpolation",
        "renderingRule": json.dumps({"rasterFunction": "None"}),
        "adjustAspectRatio": "false",
    }
    request_url = SERVICE + "/exportImage?" + urllib.parse.urlencode(parameters)
    with urllib.request.urlopen(request_url, timeout=90) as response:
        export = json.load(response)
    if "error" in export:
        raise RuntimeError(export["error"])
    if export["width"] != sample_count or export["height"] != sample_count:
        raise ValueError("Service changed the requested raster dimensions")
    for key, expected in zip(("xmin", "ymin", "xmax", "ymax"), bounds):
        if abs(export["extent"][key] - expected) > 1e-9:
            raise ValueError("Service changed the requested geographic extent")
    raster_url = export["href"]
    if urllib.parse.urlparse(raster_url).hostname != "elevation.nationalmap.gov":
        raise ValueError("Unexpected elevation download host")
    raster_url = raster_url.replace("http://", "https://", 1)
    with urllib.request.urlopen(raster_url, timeout=90) as response:
        payload = response.read()
    width, height, values = read_float_tiff(payload)
    if (width, height) != (sample_count, sample_count):
        raise ValueError("TIFF dimensions disagree with export metadata")
    provenance = {
        "source": "USGS National Map 3D Elevation Program (3DEP)",
        "service": SERVICE, "requestUrl": request_url,
        "retrievedUtc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "sha256": hashlib.sha256(payload).hexdigest(),
        "export": export, "latitude": latitude, "longitude": longitude,
        "radiusMeters": radius_meters, "sampleSpacingMeters": spacing_meters,
        "earthRadiusMeters": EARTH_RADIUS_METERS,
        "projection": "Local spherical equirectangular, X east / Z south; regional approximation only",
        "elevationUnits": "meters, source service vertical reference retained",
        "resampling": "Bilinear export; output spacing is not a claim of native source accuracy",
        "minElevationMeters": min(values), "maxElevationMeters": max(values),
    }
    return payload, provenance


def fetch():
    payload, provenance = download(LATITUDE, LONGITUDE, RADIUS_METERS, SPACING_METERS)
    destination = ROOT / "resources" / "terrain"
    destination.mkdir(parents=True, exist_ok=True)
    (destination / "rainier-dem.tif").write_bytes(payload)
    (destination / "rainier-dem.json").write_text(json.dumps(provenance, indent=2) + "\n", encoding="utf-8")
    return payload, provenance


def generate(payload, provenance):
    width, height, values = read_float_tiff(payload)
    rows = ["\t" + ", ".join(f"{value:.2f}" for value in values[row * width:(row + 1) * width]) + ","
            for row in range(height)]
    source = "\n".join([
        "--!strict", "", "local Heights = {", *rows, "}", "", "return table.freeze({",
        '\tId           = "rainier-usgs-' + provenance["sha256"][:12] + '",',
        '\tName         = "Mount Rainier summit",',
        '\tAttribution  = "USGS 3DEP; sampled DEM, not land-cover data",',
        f"\tLatitude     = {LATITUDE},", f"\tLongitude    = {LONGITUDE},",
        f"\tMinX         = {-RADIUS_METERS},", f"\tMinZ         = {-RADIUS_METERS},",
        f"\tSpacing      = {SPACING_METERS},", f"\tWidth        = {width},", f"\tHeight       = {height},",
        f"\tMinElevation = {min(values):.2f},", f"\tMaxElevation = {max(values):.2f},",
        "\tHeights      = table.freeze(Heights),", "})", "",
    ])
    destination = ROOT / "ServerStorage" / "EarthData" / "Rainier.luau"
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(source, encoding="utf-8")
    print(f"Generated {width}x{height} real DEM samples: {min(values):.2f} to {max(values):.2f} meters")


def main():
    parser = argparse.ArgumentParser(description="Fetch and bundle a small, real USGS Mount Rainier DEM")
    parser.add_argument("--offline", action="store_true", help="Regenerate from the checked-in TIFF without network access")
    arguments = parser.parse_args()
    if arguments.offline:
        destination = ROOT / "resources" / "terrain"
        payload = (destination / "rainier-dem.tif").read_bytes()
        provenance = json.loads((destination / "rainier-dem.json").read_text(encoding="utf-8"))
        if hashlib.sha256(payload).hexdigest() != provenance["sha256"]:
            raise ValueError("DEM checksum mismatch")
    else:
        payload, provenance = fetch()
    generate(payload, provenance)


if __name__ == "__main__":
    main()
