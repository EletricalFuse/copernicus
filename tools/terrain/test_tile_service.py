import hashlib
import json
from pathlib import Path
from concurrent.futures import Future
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import fetch_dem
import tile_service


class TileServiceTests(unittest.TestCase):
    def test_pack_routes_preserve_tiles_and_reject_invalid_requests(self):
        region = self.synthetic_region(2000)
        future = Future()
        future.set_result(region)
        prefix = f"/v1/rainier/2000/{region.manifest['Id']}"
        store = SimpleNamespace(get=lambda radius: future)
        for path, expected in ((prefix + "/packs/2/-1/0.json", 200),
                               (prefix + "/-1/0.json", 200),
                               (prefix + "/packs/2/90/90.json", 404),
                               (prefix + "/packs/3/0/0.json", 404),
                               (prefix + "/packs/2/0/0.json?url=example.com", 404),
                               (f"/v1/rainier/2000/{'0' * 64}/packs/2/0/0.json", 409)):
            replies = []
            request = SimpleNamespace(path=path, server=SimpleNamespace(server_port=8791, store=store),
                                      respond=lambda status, document: replies.append((status, document)))
            tile_service.Handler.do_GET(request)
            self.assertEqual(replies[0][0], expected)
            if expected == 200:
                document = region.pack(-1, 0) if "/packs/" in path else region.tile(-1, 0)
                self.assertEqual(replies[0][1], document)

    def test_absolute_form_requests_do_not_act_as_an_open_proxy(self):
        for path, expected in (("/health", 200), ("http://127.0.0.1:8791/health", 200),
                               ("http://example.com/health", 404), ("/health?url=example.com", 404)):
            replies = []
            request = SimpleNamespace(path=path, server=SimpleNamespace(server_port=8791),
                                      respond=lambda status, document: replies.append(status))
            tile_service.Handler.do_GET(request)
            self.assertEqual(replies, [expected])

    def synthetic_region(self, radius):
        extent = ((radius + tile_service.CHUNK_SIZE - 1) // tile_service.CHUNK_SIZE) * tile_service.CHUNK_SIZE
        padded = extent + tile_service.SPACING
        width = padded * 2 // tile_service.SPACING + 1
        heights = [1000 + column * 0.5 + row * 0.25 for row in range(width) for column in range(width)]
        payload = b"synthetic-test-only"
        provenance = {
            "sha256": hashlib.sha256(payload).hexdigest(),
            "latitude": fetch_dem.LATITUDE, "longitude": fetch_dem.LONGITUDE,
            "radiusMeters": padded, "sampleSpacingMeters": tile_service.SPACING,
            "retrievedUtc": "test", "projection": "test",
        }
        with patch.object(fetch_dem, "read_float_tiff", return_value=(width, width, heights)):
            return tile_service.Region(radius, payload, provenance)

    def test_stages_have_bounded_circular_coverage(self):
        for radius, count in ((2000, 12), (5000, 32), (10000, 112), (20000, 384)):
            region = self.synthetic_region(radius)
            self.assertEqual(len(region.tiles), count)
            self.assertLessEqual(count * 642, 300000)
            self.assertEqual(region.manifest["RadiusMeters"], radius)

    def test_halos_and_borders_are_identical(self):
        region = self.synthetic_region(2000)
        left = region.tile(-1, -1)
        right = region.tile(0, -1)
        below = region.tile(-1, 0)
        width = left["Width"]
        self.assertEqual(width, 19)
        self.assertEqual(len(left["Heights"]), 361)
        for row in range(width):
            for overlap in range(3):
                self.assertEqual(left["Heights"][row * width + 16 + overlap], right["Heights"][row * width + overlap])
        for overlap in range(3):
            self.assertEqual(left["Heights"][(16 + overlap) * width:(17 + overlap) * width],
                             below["Heights"][overlap * width:(overlap + 1) * width])

    def test_tiles_include_provenance_and_actual_ranges(self):
        region = self.synthetic_region(2000)
        for column, row in region.tiles:
            tile = region.tile(column, row)
            self.assertEqual(tile["Id"], region.manifest["Id"])
            self.assertEqual(tile["MinElevation"], min(tile["Heights"]))
            self.assertEqual(tile["MaxElevation"], max(tile["Heights"]))
            self.assertLess(len(tile_service.encode(tile)), 1048576)
        with self.assertRaises(KeyError):
            region.tile(90, 90)

    def test_offline_service_does_not_download(self):
        with tempfile.TemporaryDirectory() as directory:
            store = tile_service.RegionStore(directory, offline=True)
            try:
                with patch.object(fetch_dem, "download") as download:
                    with self.assertRaises(FileNotFoundError):
                        store.get(2000).result()
                    download.assert_not_called()
                    self.assertIs(store.get(2000), store.get(2000))
            finally:
                store.close()

    def test_cached_source_checksum_is_checked(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "2000"
            path.mkdir()
            (path / "source.tif").write_bytes((fetch_dem.ROOT / "resources/terrain/rainier-dem.tif").read_bytes())
            metadata = json.loads((fetch_dem.ROOT / "resources/terrain/rainier-dem.json").read_text(encoding="utf-8"))
            metadata["sha256"] = "invalid"
            (path / "source.json").write_text(json.dumps(metadata), encoding="utf-8")
            store = tile_service.RegionStore(directory, offline=True)
            try:
                with self.assertRaises(ValueError):
                    store.get(2000).result()
            finally:
                store.close()


if __name__ == "__main__":
    unittest.main()
