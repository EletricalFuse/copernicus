import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy
import rasterio
from rasterio.io import MemoryFile
from rasterio.transform import from_bounds
from shapely.geometry import Polygon

import contract
import prepare
import providers
import water
from test_processor import REGION, synthetic
from test_water import SQUARE
from test_water_validator import VALIDATOR


class ResolutionTests(unittest.TestCase):
    def test_default_identity_is_unchanged_and_unsupported_spacing_is_rejected(self):
        for base in (REGION, {**REGION, "WaterMode": "Lakes"}):
            self.assertEqual(contract.validate({**base, "ElevationSpacingMeters": 120}), base)
            fine = {**base, "ElevationSpacingMeters": 60}
            self.assertEqual(contract.validate(fine), fine)
            self.assertEqual(contract.pipeline(fine), contract.pipeline(base))
            for value in (30, 90, 240, 0, -60, 60.5, "60", True, None):
                with self.assertRaises(ValueError):
                    contract.validate({**base, "ElevationSpacingMeters": value})
        with patch.object(providers, "select", return_value=synthetic(REGION)):
            original = prepare.prepare(REGION)
            alias = prepare.prepare({**REGION, "ElevationSpacingMeters": 120})
        self.assertEqual(contract.encode(original), contract.encode(alias))

    def test_fine_grids_cover_all_radii_with_shared_halos_and_existing_byte_limits(self):
        for radius, count in ((2000, 12), (5000, 32), (10000, 112), (20000, 384)):
            with self.subTest(radius=radius):
                request = {**REGION, "RadiusMeters": radius, "ElevationSpacingMeters": 60}
                bundle = prepare.prepare(request, {"USGS": synthetic})
                self.assertEqual(bundle["Manifest"]["Spacing"], 60)
                self.assertEqual(bundle["Manifest"]["Request"], request)
                self.assertEqual(bundle["Manifest"]["TileCount"], count)
                self.assertLess(len(contract.encode(bundle)), 16777216)
                shared = {}
                seen = set()
                for pack in bundle["Packs"].values():
                    self.assertLess(len(contract.encode(pack)), 1048576)
                    for tile in pack["Tiles"]:
                        column, row = tile["Column"], tile["Row"]
                        seen.add((column, row))
                        grid = tile["Grid"]
                        self.assertEqual((grid["Spacing"], grid["Width"], grid["Height"], len(grid["Heights"])),
                                         (60, 35, 35, 1225))
                        self.assertEqual((grid["MinX"], grid["MinZ"]), (column * 1920 - 60, row * 1920 - 60))
                        for index, height in enumerate(grid["Heights"]):
                            key = (column * 32 + index % 35, row * 32 + index // 35)
                            self.assertEqual(shared.setdefault(key, height), height)
                self.assertEqual(seen, set(contract.plan(radius)))

    def test_usgs_requests_and_reads_a_real_fine_grid_raster(self):
        request = {**REGION, "ElevationSpacingMeters": 60}
        bounds = contract.bounds(request)
        width = contract.width(request)
        self.assertEqual(width, 131)
        with MemoryFile() as memory:
            with memory.open(driver="GTiff", count=1, width=width, height=width, dtype="float32",
                             crs="EPSG:4326", transform=from_bounds(*bounds, width, width)) as dataset:
                dataset.write(numpy.full((width, width), 1234.5, dtype=numpy.float32), 1)
            raster = memory.read()
        export = {"width": width, "height": width, "href": "https://elevation.nationalmap.gov/test.tif",
                  "extent": dict(zip(("xmin", "ymin", "xmax", "ymax"), bounds))}
        with patch.object(providers, "download", side_effect=[contract.encode(export), raster]) as download:
            samples, _ = providers.usgs(request)
        self.assertIn("size=131%2C131", download.call_args_list[0].args[0])
        self.assertEqual(samples.shape, (131, 131))
        self.assertTrue(numpy.all(samples == 1234.5))
        with self.assertRaises(providers.ProviderError):
            providers.checked_samples(synthetic(REGION)[0], request)

    def test_copernicus_resamples_the_source_at_each_requested_resolution(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "source.tif"
            with rasterio.open(path, "w", driver="GTiff", count=1, width=512, height=512, dtype="float32",
                               crs="EPSG:4326", transform=from_bounds(-122, 46, -121, 47, 512, 512)) as dataset:
                values = numpy.indices((512, 512))[0].astype(numpy.float32) + 1000
                dataset.write(values, 1)
            original = rasterio.open
            for spacing, width in ((120, 67), (60, 131)):
                request = contract.validate({**REGION, "ElevationSpacingMeters": spacing})
                with patch.object(providers.rasterio, "open", side_effect=lambda url: original(path)):
                    samples, metadata = providers.copernicus(request)
                self.assertEqual(samples.shape, (width, width))
                self.assertTrue(numpy.isfinite(samples).all())
                self.assertGreater(numpy.ptp(samples), 0)
                self.assertEqual(metadata["VerticalDatum"], "EGM2008")

    def test_lake_levels_use_physical_coordinates_at_both_dem_resolutions(self):
        counts = []
        for spacing in (120, 60):
            request = {**REGION, "ElevationSpacingMeters": spacing}
            axis = -contract.extent(request) - spacing + numpy.arange(contract.width(request)) * spacing
            east, south = numpy.meshgrid(axis, axis)
            samples = 1500 + east * 0.01 + south * 0.02
            height, count, _ = water.level(Polygon(SQUARE), samples, request)
            self.assertEqual(height, 1500)
            counts.append(count)
            tiny = Polygon([(11, 12), (23, 12), (23, 26), (11, 26)])
            height, count, _ = water.level(tiny, samples, request)
            self.assertEqual(height, 1500.55)
            self.assertEqual(count, 0)
        self.assertGreater(counts[1], counts[0])

    def test_cli_low_default_and_high_match_their_source_resolution(self):
        for mesh_spacing in (240, 120, 60):
            with self.subTest(mesh_spacing=mesh_spacing):
                request = dict(REGION)
                if mesh_spacing == 60:
                    request["ElevationSpacingMeters"] = 60
                bundle = prepare.prepare(request, {"USGS": synthetic})
                manifest = bundle["Manifest"]

                def response(message, timeout):
                    if message.data:
                        self.assertEqual(json.loads(message.data), request)
                        document = {"Id": "a" * 64, "State": "Ready", "Request": request, "ManifestId": manifest["Id"]}
                    elif message.full_url.endswith("manifest.json"):
                        document = manifest
                    else:
                        document = bundle["Packs"]["packs/" + message.full_url.split("/packs/")[1]]
                    return io.BytesIO(contract.encode(document))

                arguments = ["check_endpoint.py", "--endpoint", "http://127.0.0.1:8793", "--spacing", str(mesh_spacing)]
                output = io.StringIO()
                with patch("sys.argv", arguments), patch.object(VALIDATOR.getpass, "getpass", return_value="test-only-key"), \
                        patch.object(VALIDATOR.urllib.request, "urlopen", side_effect=response), contextlib.redirect_stdout(output):
                    VALIDATOR.main()
                self.assertIn("PASS 12 tiles / 4 packs", output.getvalue())
                self.assertIn(f"Resolution: mesh {mesh_spacing} m | DEM {min(mesh_spacing, 120)} m", output.getvalue())


if __name__ == "__main__":
    unittest.main()
