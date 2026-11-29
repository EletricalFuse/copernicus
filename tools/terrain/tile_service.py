import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import math
from pathlib import Path
import re
import threading
import time
import urllib.error
import urllib.parse

import fetch_dem


STAGES = (2000, 5000, 10000, 20000)
CHUNK_SIZE = 1920
SPACING = 120
DEFAULT_CACHE = fetch_dem.ROOT / "tmp" / "earth-tiles-v1"


def encode(document):
    return json.dumps(document, separators=(",", ":"), allow_nan=False).encode("utf-8")


def plan(radius):
    extent = math.ceil(radius / CHUNK_SIZE)
    tiles = []
    for row in range(-extent, extent):
        for column in range(-extent, extent):
            closest_x = max(column * CHUNK_SIZE, min(0, (column + 1) * CHUNK_SIZE))
            closest_z = max(row * CHUNK_SIZE, min(0, (row + 1) * CHUNK_SIZE))
            if closest_x ** 2 + closest_z ** 2 <= radius ** 2:
                tiles.append((column, row))
    return tiles


class Region:
    def __init__(self, radius, payload, provenance):
        if radius not in STAGES:
            raise ValueError("Unsupported test radius")
        extent = math.ceil(radius / CHUNK_SIZE) * CHUNK_SIZE
        padded = extent + SPACING
        expected = padded * 2 // SPACING + 1
        width, height, samples = fetch_dem.read_float_tiff(payload)
        if (width, height) != (expected, expected):
            raise ValueError("Cached DEM has unexpected dimensions")
        if provenance["sha256"] != hashlib.sha256(payload).hexdigest():
            raise ValueError("Cached DEM checksum mismatch")
        if (provenance["latitude"], provenance["longitude"], provenance["radiusMeters"],
                provenance["sampleSpacingMeters"]) != (fetch_dem.LATITUDE, fetch_dem.LONGITUDE, padded, SPACING):
            raise ValueError("Cached DEM geographic metadata mismatch")
        self.width = width
        self.minimum = -padded
        self.samples = [round(value, 2) for value in samples]
        self.tiles = set(plan(radius))
        self.manifest = {
            "Version": 1,
            "Id": hashlib.sha256(encode({"Radius": radius, "Source": provenance["sha256"], "Version": 1})).hexdigest(),
            "Name": "Mount Rainier elevation test",
            "Attribution": "USGS 3DEP elevation; colors are illustrative, not measured land cover",
            "Latitude": fetch_dem.LATITUDE, "Longitude": fetch_dem.LONGITUDE,
            "RadiusMeters": radius, "ChunkSizeMeters": CHUNK_SIZE, "Spacing": SPACING,
            "MinX": -extent, "MinZ": -extent, "MaxX": extent, "MaxZ": extent,
            "MinElevation": min(self.samples), "MaxElevation": max(self.samples),
            "TileCount": len(self.tiles), "Source": fetch_dem.SERVICE,
            "RetrievedUtc": provenance["retrievedUtc"], "SourceSha256": provenance["sha256"],
            "Projection": provenance["projection"], "ElevationUnits": "meters",
        }

    def tile(self, column, row):
        if (column, row) not in self.tiles:
            raise KeyError("Tile is outside the selected circular region")
        minimum_x = column * CHUNK_SIZE - SPACING
        minimum_z = row * CHUNK_SIZE - SPACING
        start_column = (minimum_x - self.minimum) // SPACING
        start_row = (minimum_z - self.minimum) // SPACING
        width = CHUNK_SIZE // SPACING + 3
        values = []
        for offset in range(width):
            start = (start_row + offset) * self.width + start_column
            values.extend(self.samples[start:start + width])
        return {
            "Id": self.manifest["Id"], "Name": self.manifest["Name"],
            "Attribution": self.manifest["Attribution"],
            "Latitude": self.manifest["Latitude"], "Longitude": self.manifest["Longitude"],
            "MinX": minimum_x, "MinZ": minimum_z, "Spacing": SPACING,
            "Width": width, "Height": width,
            "MinElevation": min(values), "MaxElevation": max(values), "Heights": values,
        }

    def pack(self, column, row):
        members = [(tile_column, tile_row)
                   for tile_column in range(column * 2, column * 2 + 2)
                   for tile_row in range(row * 2, row * 2 + 2)
                   if (tile_column, tile_row) in self.tiles]
        if not members:
            raise KeyError("Pack is outside the selected circular region")
        return {
            "Version": 1, "Id": self.manifest["Id"], "Size": 2,
            "Column": column, "Row": row,
            "Tiles": [{"Column": tile_column, "Row": tile_row, "Grid": self.tile(tile_column, tile_row)}
                      for tile_column, tile_row in members],
        }


class RegionStore:
    def __init__(self, cache=DEFAULT_CACHE, offline=False):
        self.cache = Path(cache)
        self.offline = offline
        self.lock = threading.Lock()
        self.futures = {}
        self.executor = ThreadPoolExecutor(max_workers=1)

    def prepare(self, radius):
        directory = self.cache / str(radius)
        raster_path = directory / "source.tif"
        metadata_path = directory / "source.json"
        if raster_path.exists() and metadata_path.exists():
            payload = raster_path.read_bytes()
            provenance = json.loads(metadata_path.read_text(encoding="utf-8"))
        else:
            if self.offline:
                raise FileNotFoundError(f"No cached DEM for the {radius} m test")
            padded = math.ceil(radius / CHUNK_SIZE) * CHUNK_SIZE + SPACING
            for attempt in range(3):
                try:
                    payload, provenance = fetch_dem.download(fetch_dem.LATITUDE, fetch_dem.LONGITUDE, padded, SPACING)
                    break
                except (urllib.error.URLError, TimeoutError):
                    if attempt == 2:
                        raise
                    time.sleep(2 ** attempt)
            region = Region(radius, payload, provenance)
            directory.mkdir(parents=True, exist_ok=True)
            temporary = directory / "source.tif.tmp"
            temporary.write_bytes(payload)
            temporary.replace(raster_path)
            temporary = directory / "source.json.tmp"
            temporary.write_bytes(encode(provenance))
            temporary.replace(metadata_path)
            print(f"Fetched {radius / 1000:g} km radius: {len(region.tiles)} tiles from USGS", flush=True)
            return region
        region = Region(radius, payload, provenance)
        print(f"Cached {radius / 1000:g} km radius: {len(region.tiles)} tiles", flush=True)
        return region

    def get(self, radius):
        if radius not in STAGES:
            raise KeyError("Unsupported test radius")
        with self.lock:
            future = self.futures.get(radius)
            if future is None:
                future = self.executor.submit(self.prepare, radius)
                self.futures[radius] = future
        return future

    def close(self):
        self.executor.shutdown(wait=True)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        request = urllib.parse.urlsplit(self.path)
        if request.netloc and request.netloc != f"127.0.0.1:{self.server.server_port}":
            self.respond(404, {"Error": "Unexpected service origin"})
            return
        path = request.path if not request.query else ""
        if path == "/health":
            self.respond(200, {"Service": "earth-elevation-v1", "Stages": STAGES})
            return
        route = re.fullmatch(r"/v1/rainier/(2000|5000|10000|20000)/(manifest\.json|([a-f0-9]{64})/(packs/2/)?(-?\d{1,2})/(-?\d{1,2})\.json)", path)
        if not route:
            self.respond(404, {"Error": "Unknown terrain endpoint"})
            return
        radius = int(route[1])
        try:
            future = self.server.store.get(radius)
            if not future.done():
                self.respond(202, {"State": "Preparing", "RadiusMeters": radius})
                return
            region = future.result()
            if route[2] == "manifest.json":
                self.respond(200, region.manifest)
            elif route[3] != region.manifest["Id"]:
                self.respond(409, {"Error": "Dataset changed; request a fresh manifest"})
            else:
                get_document = region.pack if route[4] else region.tile
                self.respond(200, get_document(int(route[5]), int(route[6])))
        except KeyError as error:
            self.respond(404, {"Error": str(error)})
        except Exception as error:
            print(f"Terrain request failed: {error}", flush=True)
            self.respond(502, {"Error": "Elevation preparation failed; inspect the tile-service log and restart it to retry"})

    def respond(self, status, document):
        payload = encode(document)
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        try:
            self.wfile.write(payload)
        except (BrokenPipeError, ConnectionResetError):
            pass


def main():
    parser = argparse.ArgumentParser(description="Local Studio elevation service; no arbitrary URLs or global downloads")
    parser.add_argument("--port", type=int, default=8791)
    parser.add_argument("--cache", type=Path, default=DEFAULT_CACHE)
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--prepare", type=int, choices=STAGES)
    parser.add_argument("--prepare-only", action="store_true")
    arguments = parser.parse_args()
    store = RegionStore(arguments.cache, arguments.offline)
    server = None
    try:
        if arguments.prepare:
            store.get(arguments.prepare).result()
        if arguments.prepare_only:
            if not arguments.prepare:
                parser.error("--prepare-only requires --prepare")
            return
        server = ThreadingHTTPServer(("127.0.0.1", arguments.port), Handler)
        server.store = store
        print(f"Studio-only terrain service: http://127.0.0.1:{arguments.port}", flush=True)
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        if server:
            server.server_close()
        store.close()


if __name__ == "__main__":
    main()
