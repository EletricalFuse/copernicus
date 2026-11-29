import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy
import rasterio
from rasterio.transform import from_bounds

import appearance
import contract
import prepare
import providers
from test_processor import REGION, synthetic
from test_water_validator import VALIDATOR
from test_water import SQUARE, payload, way


def reader(request, imagery):
    width = contract.width(request)
    rows, columns = numpy.indices((width, width))
    if not imagery:
        return numpy.where(columns % 2 == 0, 30, 60).astype(numpy.uint8)
    return numpy.array([2000 + columns * 2, 600 + rows, 300 + rows + columns], dtype=numpy.float32)


class AppearanceTests(unittest.TestCase):
    def test_twenty_km_full_snapshot_budgets_and_sources(self):
        request = {**REGION, "RadiusMeters": 20000, "ElevationSpacingMeters": 60,
                   "AppearanceMode": "Dual", "WaterMode": "Lakes"}
        bundle = prepare.prepare(request, {"USGS": synthetic}, payload(way(1, SQUARE)), reader)
        self.assertEqual(bundle["Manifest"]["TileCount"], 384)
        self.assertIn("Water", bundle["Manifest"])
        self.assertIn("Appearance", bundle["Manifest"])
        VALIDATOR.validate_appearance(bundle["Manifest"], "Dual")
        self.assertLess(len(contract.encode(bundle)), 16777216)
        for pack in bundle["Packs"].values():
            self.assertLess(len(contract.encode(pack)), 1048576)
        alps = {**request, "LatitudeE6": 46498000, "LongitudeE6": 7727000}
        self.assertLessEqual(len(appearance.sources(alps, True)), 4)
        self.assertLessEqual(len(appearance.sources(alps, False)), 4)

    def test_opt_in_identity_and_limits(self):
        legacy = contract.validate(REGION)
        self.assertNotIn("AppearanceMode", legacy)
        dual = {**REGION, "AppearanceMode": "Dual"}
        self.assertEqual(contract.pipeline(dual), "earth-appearance-v1")
        self.assertNotEqual(contract.pipeline(dual), contract.pipeline(legacy))
        for value in ("Legacy", "Other", True, None):
            with self.assertRaises(ValueError):
                contract.validate({**REGION, "AppearanceMode": value})
        with self.assertRaises(ValueError):
            contract.validate({**dual, "RadiusMeters": 3000})
        with patch.object(appearance, "prepare", side_effect=AssertionError("Legacy requested imagery")):
            bundle = prepare.prepare(legacy, {"USGS": synthetic})
        self.assertNotIn("Appearance", bundle["Manifest"])

    def test_color_order_fixed_transform_and_nodata(self):
        colors = appearance.rgb8(numpy.array([[[3500, 0, 10001]], [[875, 100, 100]], [[100, 100, 100]]], dtype=float))
        self.assertEqual(colors[0, 0] // 65536, 255)
        self.assertGreater(colors[0, 0] // 256 % 256, colors[0, 0] % 256)
        self.assertEqual(colors[0, 1:].tolist(), [-1, -1])
        request = {**REGION, "AppearanceMode": "Dual"}
        def partial(document, imagery):
            values = reader(document, imagery).copy()
            if imagery:
                values[:, 0, 0] = numpy.nan
            else:
                values[0, 0] = 0
            return values
        classes, rgb, metadata = appearance.prepare(request, partial)
        self.assertEqual(classes[0, 0], 0)
        self.assertEqual(rgb[0, 0], -1)
        self.assertEqual(metadata["ImageryValidSamples"], metadata["SampleCount"] - 1)
        self.assertEqual(metadata["LandCoverValidSamples"], metadata["SampleCount"] - 1)
        for channel in (False, True):
            def empty(document, imagery):
                values = reader(document, imagery)
                return numpy.zeros_like(values) if imagery == channel else values
            with self.assertRaises(providers.ProviderError):
                appearance.prepare(request, empty)
        with self.assertRaises(providers.ProviderError):
            appearance.prepare(request, lambda *_: numpy.array([[42]]))
        with self.assertRaises(providers.ProviderError):
            appearance.prepare(request, lambda document, imagery: reader(document, imagery) * (1 if imagery else 0) + (0 if imagery else 42))
        with self.assertRaises(providers.ProviderError):
            appearance.prepare(request, lambda *_: (_ for _ in ()).throw(OSError("offline")))

    def test_source_paths_use_southwest_coordinates_for_both_hemispheres(self):
        alps = {**REGION, "LatitudeE6": 46498000, "LongitudeE6": 7727000}
        self.assertIn("N45E006_Map.tif", appearance.sources(alps, False)[0])
        self.assertIn("N46/ESA_WorldCover_10m_2021_v200_N46E007_S2RGBNIR.tif", appearance.sources(alps, True)[0])
        south = {**REGION, "LatitudeE6": -33100000, "LongitudeE6": -70100000}
        self.assertIn("S36W072_Map.tif", appearance.sources(south, False)[0])
        self.assertIn("S34W071_S2RGBNIR.tif", appearance.sources(south, True)[0])

    def test_appearance_preserves_lake_levels_and_elevation_grids(self):
        request = {**REGION, "WaterMode": "Lakes", "ElevationSpacingMeters": 60}
        lakes = payload(way(1, SQUARE))
        legacy = prepare.prepare(request, {"USGS": synthetic}, lakes)
        dual = prepare.prepare({**request, "AppearanceMode": "Dual"}, {"USGS": synthetic}, lakes, reader)
        self.assertEqual(legacy["Manifest"]["Water"]["Bodies"], dual["Manifest"]["Water"]["Bodies"])
        self.assertEqual(legacy["Manifest"]["SampleSha256"], dual["Manifest"]["SampleSha256"])
        self.assertNotEqual(legacy["Manifest"]["Id"], dual["Manifest"]["Id"])
        for path, pack in legacy["Packs"].items():
            for original, colored in zip(pack["Tiles"], dual["Packs"][path]["Tiles"]):
                self.assertEqual(original["Grid"]["Heights"], colored["Grid"]["Heights"])
                self.assertIn("Appearance", colored["Grid"])

    def test_actual_raster_reading_band_order_resampling_and_alignment(self):
        request = {**REGION, "AppearanceMode": "Dual", "ElevationSpacingMeters": 60}
        width = contract.width(request)
        with tempfile.TemporaryDirectory() as directory:
            original = rasterio.open
            for imagery in (False, True):
                path = Path(directory) / "source.tif"
                values = reader(request, imagery)
                bands = numpy.concatenate([values, values[:1]], axis=0) if imagery else values[None, :, :]
                with original(path, "w", driver="GTiff", count=len(bands), width=width, height=width,
                              dtype="uint16" if imagery else "uint8", nodata=0, crs="EPSG:4326",
                              transform=from_bounds(*contract.bounds(request), width, width)) as source:
                    source.write(bands.astype(numpy.uint16 if imagery else numpy.uint8))
                    source.update_tags(bands="Band 1: B04 (Red), Band 2: B03 (Green), Band 3: B02 (Blue), Band 4: B08 (Infrared)")
                with patch.object(appearance.rasterio, "open", side_effect=lambda _: original(path)):
                    actual = appearance.read_channel(request, imagery)
                numpy.testing.assert_allclose(actual, values, atol=0.001)
                if imagery:
                    with original(path, "r+") as source:
                        source.update_tags(bands="blue first")
                    with patch.object(appearance.rasterio, "open", side_effect=lambda _: original(path)), self.assertRaises(providers.ProviderError):
                        appearance.read_channel(request, True)

    def test_packed_snapshot_shared_halos_hashes_bounds_and_cli(self):
        for spacing in (120, 60):
            request = contract.validate({**REGION, "AppearanceMode": "Dual", "ElevationSpacingMeters": spacing})
            bundle = prepare.prepare(request, {"USGS": synthetic}, appearance_reader=reader)
            manifest = bundle["Manifest"]
            VALIDATOR.validate_appearance(manifest, "Dual")
            shared = {}
            for pack in bundle["Packs"].values():
                self.assertLess(len(contract.encode(pack)), 1048576)
                for tile in pack["Tiles"]:
                    grid = tile["Grid"]
                    VALIDATOR.validate_appearance_grid(grid, "Dual")
                    for index, value in enumerate(zip(grid["Appearance"]["Classes"], grid["Appearance"]["Rgb"])):
                        key = tile["Column"] * (1920 // spacing) + index % grid["Width"], tile["Row"] * (1920 // spacing) + index // grid["Width"]
                        self.assertEqual(shared.setdefault(key, value), value)
            self.assertLess(len(contract.encode(bundle)), 16777216)
            self.assertEqual(manifest["Appearance"]["ClassSha256"], contract.digest(reader(request, False).tolist()))
            def response(message, timeout):
                if message.data:
                    self.assertEqual(json.loads(message.data), request)
                    document = {"Id": "a" * 64, "State": "Ready", "Request": request, "ManifestId": manifest["Id"]}
                elif message.full_url.endswith("manifest.json"):
                    document = manifest
                else:
                    document = bundle["Packs"]["packs/" + message.full_url.split("/packs/")[1]]
                return io.BytesIO(contract.encode(document))
            arguments = ["check_endpoint.py", "--endpoint", "http://127.0.0.1:8793", "--spacing", str(spacing), "--appearance", "Dual"]
            output = io.StringIO()
            with patch("sys.argv", arguments), patch.object(VALIDATOR.getpass, "getpass", return_value="test-only-key"), \
                    patch.object(VALIDATOR.urllib.request, "urlopen", side_effect=response), contextlib.redirect_stdout(output):
                VALIDATOR.main()
            self.assertIn("PASS 12 tiles / 4 packs", output.getvalue())
            self.assertIn("Appearance: Dual", output.getvalue())
            broken = json.loads(contract.encode(bundle))
            broken["Manifest"]["Appearance"]["SampleCount"] = 1
            with self.assertRaises(ValueError):
                VALIDATOR.validate_appearance(broken["Manifest"], "Dual")
            for value in (-2, 16777216, 1.5, True, None):
                grid = next(iter(broken["Packs"].values()))["Tiles"][0]["Grid"]
                grid["Appearance"]["Rgb"][0] = value
                with self.assertRaises(ValueError):
                    VALIDATOR.validate_appearance_grid(grid, "Dual")


if __name__ == "__main__":
    unittest.main()
