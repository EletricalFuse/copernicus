import argparse
import getpass
import json
import math
import os
from pathlib import Path
import time
import urllib.error
import urllib.parse
import urllib.request


def read_local_key(path=None):
    path = path or Path(__file__).with_name(".dev.vars")
    try:
        lines = path.read_text(encoding="utf-8-sig").splitlines()
    except (OSError, UnicodeError):
        raise ValueError("Cannot read tools/terrain/ondemand/.dev.vars; keep the existing local test key in that file") from None
    values = [line.partition("=")[2].strip() for line in lines
              if line.partition("=")[0].strip() == "TERRAIN_API_KEY"]
    if len(values) != 1:
        raise ValueError("The local .dev.vars must contain exactly one TERRAIN_API_KEY entry")
    key = values[0]
    if len(key) >= 2 and key[0] == key[-1] and key[0] in ('"', "'"):
        key = key[1:-1]
    if not 32 <= len(key) <= 480 or not all(33 <= ord(character) <= 126 for character in key):
        raise ValueError("The local TERRAIN_API_KEY must be 32-480 printable characters on one line, optionally quoted")
    return key


def http_error_detail(error, key):
    try:
        payload = error.read(4097)
        if len(payload) > 4096:
            return "Error response exceeds the diagnostic size limit"
        document = json.loads(payload)
        message = document.get("Error") if isinstance(document, dict) else None
        if not isinstance(message, str) or not message.strip():
            return "Unrecognized JSON error response"
        if key:
            message = message.replace(key, "[redacted]")
        message = "".join(character if character.isprintable() else " " for character in message)
        return " ".join(message.split())[:200]
    except (OSError, ValueError, TypeError, AttributeError):
        return "Error response is missing, unreadable or not JSON"
    finally:
        error.close()


def validate_appearance(manifest, mode):
    appearance = manifest.get("Appearance")
    if mode != "Dual":
        if appearance is not None:
            raise ValueError("Unexpected appearance snapshot")
        return
    if (not isinstance(appearance, dict) or appearance.get("Version") != 1 or appearance.get("Mode") != "Dual"
            or appearance.get("LandCover") != "ESA WorldCover 2021 v200"
            or appearance.get("Imagery") != "ESA WorldCover Sentinel-2 2021 RGBNIR v200"):
        raise ValueError("Invalid dual-channel appearance snapshot")
    for field in ("Attribution", "ColorTransform", "Sampling", "MissingPolicy", "RetrievedUtc"):
        if not isinstance(appearance.get(field), str) or not 0 < len(appearance[field]) <= 1024:
            raise ValueError("Missing appearance provenance")
    for field in ("ClassSha256", "RgbSha256"):
        value = appearance.get(field)
        if not isinstance(value, str) or len(value) != 64 or any(character not in "0123456789abcdef" for character in value):
            raise ValueError("Invalid appearance identity")
    width = (manifest["MaxX"] - manifest["MinX"]) // manifest["Spacing"] + 3
    if appearance.get("SampleCount") != width * width:
        raise ValueError("Appearance sampling extent mismatch")
    for field in ("LandCoverValidSamples", "ImageryValidSamples"):
        if type(appearance.get(field)) is not int or not 0 < appearance[field] <= appearance["SampleCount"]:
            raise ValueError("Invalid appearance coverage")


def validate_appearance_grid(grid, mode):
    appearance = grid.get("Appearance")
    if mode != "Dual":
        if appearance is not None:
            raise ValueError("Unexpected tile appearance")
        return
    count = grid["Width"] * grid["Height"]
    if (not isinstance(appearance, dict) or any(not isinstance(appearance.get(field), list)
            or len(appearance[field]) != count for field in ("Classes", "Rgb"))):
        raise ValueError("Invalid appearance grid dimensions")
    if any(type(value) is not int or value not in (0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 95, 100)
           for value in appearance["Classes"]):
        raise ValueError("Invalid land-cover class")
    if any(type(value) is not int or not -1 <= value <= 16777215 for value in appearance["Rgb"]):
        raise ValueError("Invalid imagery color")


def main():
    parser = argparse.ArgumentParser(description="Validate one on-demand elevation job and its warm-cache reuse")
    target = parser.add_mutually_exclusive_group(required=True)
    target.add_argument("--endpoint")
    target.add_argument("--local-lake", action="store_true",
                        help="Test the local 2 km Oeschinensee lake preset using .dev.vars directly; no key prompt")
    parser.add_argument("--latitude", type=float)
    parser.add_argument("--longitude", type=float)
    parser.add_argument("--radius", type=int, choices=(2000, 5000, 10000, 20000), default=2000)
    parser.add_argument("--provider", choices=("Auto", "USGS", "Copernicus"), default="Auto")
    parser.add_argument("--water", choices=("None", "Lakes"))
    parser.add_argument("--appearance", choices=("Legacy", "Dual"), default="Legacy")
    parser.add_argument("--spacing", type=int, choices=(60, 120, 240), default=120,
                        help="Mesh spacing in meters: 60 High, 120 Default, 240 Low; Low reuses 120 m DEM data")
    parser.add_argument("--retry-failed", action="store_true", help="Explicitly retry a failed job, consuming one admission")
    arguments = parser.parse_args()
    if arguments.latitude is None:
        arguments.latitude = 46.498 if arguments.local_lake else 46.8523
    if arguments.longitude is None:
        arguments.longitude = 7.727 if arguments.local_lake else -121.7603
    if arguments.water is None:
        arguments.water = "Lakes" if arguments.local_lake else "None"
    if arguments.local_lake:
        arguments.endpoint = "http://127.0.0.1:8793"
    endpoint = arguments.endpoint.rstrip("/")
    parsed = urllib.parse.urlsplit(endpoint)
    if (parsed.scheme != "https" and not (parsed.scheme == "http" and parsed.hostname == "127.0.0.1")
            or parsed.path or parsed.query or parsed.fragment or parsed.username or parsed.password):
        parser.error("Use an HTTPS origin or a loopback HTTP origin")
    if arguments.local_lake:
        try:
            key = read_local_key()
        except ValueError as error:
            parser.error(str(error))
    else:
        key = os.environ.get("TERRAIN_API_KEY") or getpass.getpass("Terrain API key (hidden): ")
    if not key or len(key) > 480 or any(not 33 <= ord(character) <= 126 for character in key):
        parser.error("Terrain API key must contain only printable ASCII characters without spaces or control characters (maximum 480 characters). Re-enter the raw key, without quotes or a Bearer prefix.")
    request = {"LatitudeE6": math.floor(arguments.latitude * 1e6 + 0.5),
               "LongitudeE6": math.floor(arguments.longitude * 1e6 + 0.5),
               "RadiusMeters": arguments.radius, "ElevationProvider": arguments.provider}
    if arguments.water == "Lakes":
        budget_scale = max(1, arguments.radius // 2000)
        request["WaterMode"] = "Lakes"
    spacing = min(arguments.spacing, 120)
    segments = 1920 // spacing
    width = segments + 3
    if spacing != 120:
        request["ElevationSpacingMeters"] = spacing
    if arguments.appearance == "Dual":
        request["AppearanceMode"] = "Dual"
    headers = {"Authorization": "Bearer " + key, "Content-Type": "application/json",
               "User-Agent": "Copernicus-Elevation-Validator/0.2"}
    requests = 0

    def fetch(path, document=None):
        nonlocal requests
        requests += 1
        body = json.dumps(document).encode() if document is not None else None
        message = urllib.request.Request(endpoint + path, data=body, headers=headers)
        try:
            with urllib.request.urlopen(message, timeout=30) as response:
                payload = response.read(1048577)
                if len(payload) > 1048576:
                    raise ValueError("Oversized terrain response")
                return json.loads(payload)
        except urllib.error.HTTPError as error:
            if error.code == 401 and arguments.local_lake:
                error.close()
                parser.exit(1, "Local key rejected (401). Restart npm run dev in tools/terrain/ondemand to reload .dev.vars.\n")
            method = "POST" if document is not None else "GET"
            parser.exit(1, f"Terrain HTTP {error.code} ({method} {path}): {http_error_detail(error, key)}\n")

    started = time.monotonic()
    job = fetch("/v2/regions", request)
    job_id = job["Id"]
    if job["State"] == "Failed" and arguments.retry_failed:
        job = fetch("/v2/jobs/" + job_id + "/retry", {})
    previous_state = None
    while True:
        if job["Id"] != job_id or job["Request"] != request:
            raise ValueError("Job identity changed")
        if job["State"] != previous_state:
            print(f"Job {job_id[:12]}: {job['State']}", flush=True)
            previous_state = job["State"]
        if job["State"] == "Ready":
            break
        if job["State"] == "Failed":
            raise RuntimeError(job.get("Error", "Preparation failed"))
        if job["State"] not in ("Queued", "Preparing") or time.monotonic() - started > 1800:
            raise TimeoutError("Job did not become ready within 30 minutes")
        time.sleep(3)
        job = fetch("/v2/jobs/" + job_id)
    dataset_id = job["ManifestId"]
    if len(dataset_id) != 64 or any(character not in "0123456789abcdef" for character in dataset_id):
        raise ValueError("Invalid dataset identity")
    prefix = "/v2/datasets/" + dataset_id
    manifest = fetch(prefix + "/manifest.json")
    if manifest["Id"] != dataset_id or manifest["Request"] != request or manifest["Version"] != 2:
        raise ValueError("Manifest identity mismatch")
    expected_pipeline = "earth-lakes-v1" if arguments.water == "Lakes" else "earth-elevation-v2-1"
    if arguments.appearance == "Dual":
        expected_pipeline = "earth-appearance-v1"
    if manifest["Pipeline"] != expected_pipeline:
        raise ValueError("Manifest pipeline mismatch")
    if manifest["Spacing"] != spacing or manifest["ChunkSizeMeters"] != 1920:
        raise ValueError("Manifest resolution mismatch")
    validate_appearance(manifest, arguments.appearance)
    water = manifest.get("Water")
    if arguments.water == "Lakes":
        if (not isinstance(water, dict) or water.get("Version") != 1 or water.get("Mode") != "Lakes"
                or water.get("Provider") != "OpenStreetMap" or water.get("VerticalDatum") != manifest["VerticalDatum"]
                or not isinstance(water.get("Bodies"), list) or len(water["Bodies"]) > 32 * budget_scale
                or not isinstance(water.get("Skipped"), list) or len(water["Skipped"]) > 64 * budget_scale):
            raise ValueError("Invalid lake snapshot")
        count = 0
        for body in water["Bodies"]:
            if not math.isfinite(body["Height"]) or not manifest["MinElevation"] <= body["Height"] <= manifest["MaxElevation"]:
                raise ValueError("Lake level outside the DEM range")
            if not body["Triangles"]:
                raise ValueError("Empty lake body")
            for face in body["Triangles"]:
                count += 1
                if len(face) != 6 or not all(isinstance(value, (int, float)) and math.isfinite(value)
                                            and manifest["MinX" if index % 2 == 0 else "MinZ"] <= value
                                            <= manifest["MaxX" if index % 2 == 0 else "MaxZ"] for index, value in enumerate(face)):
                    raise ValueError("Invalid lake coordinates")
                if (face[2] - face[0]) * (face[5] - face[1]) - (face[3] - face[1]) * (face[4] - face[0]) <= 0:
                    raise ValueError("Invalid lake winding")
        if count > 512 * budget_scale:
            raise ValueError("Too many lake triangles")
    elif water is not None:
        raise ValueError("Unexpected water in elevation-only snapshot")
    extent = math.ceil(arguments.radius / 1920)
    tiles = {(column, row) for row in range(-extent, extent) for column in range(-extent, extent)
             if max(column * 1920, min(0, (column + 1) * 1920)) ** 2
             + max(row * 1920, min(0, (row + 1) * 1920)) ** 2 <= arguments.radius ** 2}
    packs = sorted({(column // 2, row // 2) for column, row in tiles})
    shared = {}
    shared_appearance = {}
    seen = set()
    for column, row in packs:
        pack = fetch(f"{prefix}/packs/2/{column}/{row}.json")
        if (pack["Version"], pack["Id"], pack["Size"], pack["Column"], pack["Row"]) != (1, dataset_id, 2, column, row):
            raise ValueError("Pack identity mismatch")
        for tile in pack["Tiles"]:
            tile_key = tile["Column"], tile["Row"]
            if tile_key not in tiles or tile_key in seen or (tile_key[0] // 2, tile_key[1] // 2) != (column, row):
                raise ValueError("Unexpected or repeated tile")
            seen.add(tile_key)
            grid = tile["Grid"]
            validate_appearance_grid(grid, arguments.appearance)
            if (grid["Id"], grid["Spacing"], grid["Width"], grid["Height"], len(grid["Heights"])) != (
                    dataset_id, spacing, width, width, width * width):
                raise ValueError("Invalid tile dimensions")
            if (grid["Latitude"], grid["Longitude"], grid["MinX"], grid["MinZ"]) != (
                    request["LatitudeE6"] / 1e6, request["LongitudeE6"] / 1e6,
                    tile_key[0] * 1920 - spacing, tile_key[1] * 1920 - spacing):
                raise ValueError("Tile origin mismatch")
            for index, height in enumerate(grid["Heights"]):
                if not math.isfinite(height) or not -500 < height < 9000:
                    raise ValueError("Invalid elevation")
                sample_key = tile_key[0] * segments + index % width, tile_key[1] * segments + index // width
                if shared.setdefault(sample_key, height) != height:
                    raise ValueError("Sampling halo seam mismatch")
                if arguments.appearance == "Dual":
                    value = grid["Appearance"]["Classes"][index], grid["Appearance"]["Rgb"][index]
                    if shared_appearance.setdefault(sample_key, value) != value:
                        raise ValueError("Appearance sampling halo seam mismatch")
    if seen != tiles or manifest["TileCount"] != len(tiles):
        raise ValueError("Incomplete region")
    warm = fetch("/v2/regions", request)
    if warm["State"] != "Ready" or warm["ManifestId"] != dataset_id or warm["Id"] != job_id:
        raise ValueError("Warm request did not reuse the pinned dataset")
    print(f"PASS {len(tiles)} tiles / {len(packs)} packs; source {manifest['Provider']}; warm snapshot unchanged")
    print(f"Requests: {requests} | Elapsed: {time.monotonic() - started:.2f}s | Datum: {manifest['VerticalDatum']}")
    print(f"Fallback: {manifest['FallbackReason'] or 'None'}")
    print(f"Resolution: mesh {arguments.spacing} m | DEM {spacing} m")
    appearance = manifest.get("Appearance")
    if appearance is not None:
        print(f"Appearance: Dual | {appearance['LandCover']}")
        print(f"Imagery: {appearance['Imagery']}")
        print(f"Grid coverage: land cover {appearance['LandCoverValidSamples'] / appearance['SampleCount']:.1%} "
              f"| RGB {appearance['ImageryValidSamples'] / appearance['SampleCount']:.1%}")
        print(appearance["MissingPolicy"])
        print(appearance["Attribution"])
    if water is not None:
        print(f"Water: {len(water['Bodies'])} lake bodies / {count} source triangles; {len(water['Skipped'])} omitted")
        print(f"Levels: {water['HeightMethod']}")
        for body in water["Bodies"]:
            print(f"  {body['Id']}: {body['Height']:.2f} m; {body['SampleCount']} DEM samples; spread {body['HeightSpreadMeters']:.2f} m")
        for skipped in water["Skipped"]:
            print(f"  Omitted {skipped['Id']}: {skipped['Reason']}")
        if not water["Bodies"]:
            print("No supported lakes in this snapshot; choose a lake location for the visual test.")
        print(water["Attribution"])


if __name__ == "__main__":
    main()
