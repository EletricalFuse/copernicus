import json
import math
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import numpy
import rasterio
from rasterio.transform import from_bounds

import contract
import prepare
import providers


REGION = {"LatitudeE6": 46852300, "LongitudeE6": -121760300, "RadiusMeters": 2000, "ElevationProvider": "Auto"}


def synthetic(request, provider="USGS"):
    width = contract.width(request)
    samples = numpy.arange(width * width, dtype=float).reshape(width, width) / 100 + 1000
    return samples, {
        "Provider": provider, "Source": "Synthetic test only", "SourceSha256": "b" * 64,
        "Attribution": "Synthetic test only", "VerticalDatum": "Test", "SurfaceModel": "Test", "Sources": [],
    }


class ProcessorTests(unittest.TestCase):
    def test_request_limits_and_source_tile_names(self):
        for change in ({"LatitudeE6": True}, {"LatitudeE6": 1.5}, {"RadiusMeters": 3000}, {"Url": "file:///x"},
                       {"LatitudeE6": 74999999}, {"LongitudeE6": 179999999}, {"ElevationProvider": "Unknown"}):
            with self.assertRaises(ValueError):
                contract.validate({**REGION, **change})
        urls = providers.copernicus_urls(REGION)
        self.assertIn("N46_00_W122_00", urls[0])
        self.assertTrue(providers.usgs_candidate(REGION))
        self.assertFalse(providers.usgs_candidate({**REGION, "LongitudeE6": 7000000}))

    def test_provider_fallback_is_whole_region_and_explicit_selection_does_not_switch(self):
        calls = []

        def missing(request):
            calls.append("USGS")
            raise providers.ProviderError("Missing sample")

        def fallback(request):
            calls.append("Copernicus")
            return synthetic(request, "Copernicus")

        adapters = {"USGS": missing, "Copernicus": fallback}
        samples, metadata = providers.select(REGION, adapters, pause=lambda seconds: None)
        self.assertEqual(calls, ["USGS", "USGS", "Copernicus"])
        self.assertEqual(metadata["Provider"], "Copernicus")
        self.assertIn("USGS", metadata["FallbackReason"])
        self.assertEqual(samples.shape, (67, 67))
        calls.clear()
        with self.assertRaises(providers.ProviderError):
            providers.select({**REGION, "ElevationProvider": "USGS"}, adapters, pause=lambda seconds: None)
        self.assertEqual(calls, ["USGS", "USGS"])
        calls.clear()
        providers.select({**REGION, "LongitudeE6": 7000000}, adapters, pause=lambda seconds: None)
        self.assertEqual(calls, ["Copernicus"])

    def test_no_data_is_not_ocean_and_alignment_is_required(self):
        valid, _ = synthetic(REGION)
        for invalid in (numpy.full(valid.shape, numpy.nan), numpy.full(valid.shape, -999999), valid[:-1],
                        numpy.ma.masked_array(valid, mask=numpy.ones(valid.shape, dtype=bool))):
            with self.assertRaises(providers.ProviderError):
                providers.checked_samples(invalid, REGION)
        zero = providers.checked_samples(numpy.zeros(valid.shape), REGION)
        self.assertEqual(zero.min(), 0)

    def test_all_radii_tiles_and_sampling_halos_agree(self):
        for radius, expected in ((2000, 12), (5000, 32), (10000, 112), (20000, 384)):
            request = {**REGION, "RadiusMeters": radius}
            bundle = prepare.prepare(request, {"USGS": synthetic})
            manifest = bundle["Manifest"]
            self.assertEqual(manifest["TileCount"], expected)
            self.assertEqual(manifest["Request"], request)
            shared = {}
            total = 0
            for path, pack in bundle["Packs"].items():
                self.assertEqual(path, f"packs/2/{pack['Column']}/{pack['Row']}.json")
                for tile in pack["Tiles"]:
                    grid = tile["Grid"]
                    self.assertEqual(len(grid["Heights"]), 361)
                    self.assertEqual(grid["Id"], manifest["Id"])
                    for index, height in enumerate(grid["Heights"]):
                        key = (tile["Column"] * 16 + index % 19, tile["Row"] * 16 + index // 19)
                        self.assertEqual(shared.setdefault(key, height), height)
                    total += 1
            self.assertEqual(total, expected)
            self.assertLess(len(contract.encode(bundle)), 16777216)

    def test_copernicus_real_raster_reader_on_an_aligned_synthetic_geotiff(self):
        bounds = contract.bounds(REGION)
        west, south, east, north = math.floor(bounds[0]), math.floor(bounds[1]), math.ceil(bounds[2]), math.ceil(bounds[3])
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "source.tif"
            with rasterio.open(path, "w", driver="GTiff", count=1, width=512, height=512, dtype="float32",
                               crs="EPSG:4326", transform=from_bounds(west, south, east, north, 512, 512)) as dataset:
                dataset.write(numpy.full((512, 512), 1234.5, dtype=numpy.float32), 1)
            original = rasterio.open
            with patch.object(providers.rasterio, "open", side_effect=lambda url: original(path)):
                samples, metadata = providers.copernicus(REGION)
            self.assertEqual(samples.shape, (67, 67))
            self.assertTrue(numpy.all(samples == 1234.5))
            self.assertEqual(metadata["VerticalDatum"], "EGM2008")

    def test_download_host_validation_blocks_arbitrary_urls_and_credentials(self):
        for url in ("file:///source.tif", "http://elevation.nationalmap.gov/x", "https://localhost/x",
                    "https://elevation.nationalmap.gov.evil.test/x", "https://user@elevation.nationalmap.gov/x"):
            with self.assertRaises(providers.ProviderError):
                providers.check_url(url)

    def test_copernicus_cross_degree_boundary_has_no_missing_row(self):
        request = {**REGION, "LatitudeE6": 46020700, "LongitudeE6": 7749100}
        with tempfile.TemporaryDirectory() as directory:
            paths = {}
            for latitude in (45, 46):
                path = Path(directory) / f"{latitude}.tif"
                resolution = 1 / 512
                transform = from_bounds(7 - resolution / 2, latitude + resolution / 2,
                                        8 - resolution / 2, latitude + 1 + resolution / 2, 512, 512)
                with rasterio.open(path, "w", driver="GTiff", count=1, width=512, height=512, dtype="float32",
                                   crs="EPSG:4326", transform=transform) as dataset:
                    dataset.write(numpy.full((512, 512), 2500, dtype=numpy.float32), 1)
                paths[latitude] = path
            original = rasterio.open
            with patch.object(providers.rasterio, "open", side_effect=lambda url: original(paths[45 if "N45_" in url else 46])):
                samples, _ = providers.copernicus(request)
            self.assertTrue(numpy.isfinite(samples).all())
            self.assertTrue(numpy.all(samples == 2500))


if __name__ == "__main__":
    unittest.main()
