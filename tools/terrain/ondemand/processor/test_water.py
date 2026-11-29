import json
import math
import unittest
from unittest.mock import patch

import numpy
from shapely.geometry import Polygon, Point
from shapely.ops import unary_union

import contract
import prepare
import water
from providers import ProviderError
from test_processor import REGION, synthetic


REQUEST = {**REGION, "WaterMode": "Lakes"}


def coordinates(points):
    return [{"lat": REGION["LatitudeE6"] / 1e6 - math.degrees(south / contract.EARTH_RADIUS),
             "lon": REGION["LongitudeE6"] / 1e6 + math.degrees(east / contract.EARTH_RADIUS)
             / math.cos(math.radians(REGION["LatitudeE6"] / 1e6))} for east, south in points]


def way(identity, points, **tags):
    return {"type": "way", "id": identity, "tags": {"natural": "water", **tags}, "geometry": coordinates(points)}


def payload(*elements):
    return json.dumps({"elements": elements}).encode()


SQUARE = [(-600, -600), (600, -600), (600, 600), (-600, 600), (-600, -600)]


class WaterTests(unittest.TestCase):
    def test_large_region_overlap_is_explicit_and_deterministic(self):
        request = {**REQUEST, "RadiusMeters": 20000}
        samples = synthetic(request)[0]
        first = water.prepare(request, samples, "Test", payload(way(2, SQUARE), way(1, SQUARE)))
        second = water.prepare(request, samples, "Test", payload(way(1, SQUARE), way(2, SQUARE)))
        self.assertEqual(first["Bodies"], second["Bodies"])
        self.assertEqual(first["Skipped"], second["Skipped"])
        self.assertEqual(first["Bodies"][0]["Id"], "way/1")
        self.assertEqual(first["Skipped"][0]["Id"], "way/2")
        self.assertIn("retained way/1", first["Skipped"][0]["Reason"])

    def test_request_is_opt_in_and_elevation_contract_is_unchanged(self):
        self.assertEqual(contract.validate(REGION), REGION)
        self.assertEqual(contract.pipeline(REGION), "earth-elevation-v2-1")
        self.assertEqual(contract.validate(REQUEST), REQUEST)
        self.assertEqual(contract.pipeline(REQUEST), "earth-lakes-v1")
        for change in ({"WaterMode": "None"}, {"WaterMode": "Oceans"}, {"RadiusMeters": 3000}):
            with self.assertRaises(ValueError):
                contract.validate({**REQUEST, **change})

    def test_dem_derived_height_and_atomic_manifest_metadata(self):
        bundle = prepare.prepare(REQUEST, {"USGS": synthetic}, payload(way(1, SQUARE, ele="99999")))
        layer = bundle["Manifest"]["Water"]
        self.assertEqual(layer["VerticalDatum"], bundle["Manifest"]["VerticalDatum"])
        self.assertEqual(len(layer["Bodies"]), 1)
        body = layer["Bodies"][0]
        self.assertEqual(body["Height"], 1022.44)
        self.assertGreater(body["SampleCount"], 0)
        self.assertEqual(len(body["Triangles"]), 2)
        self.assertIn("OpenStreetMap", bundle["Manifest"]["Attribution"])
        dry = prepare.prepare(REGION, {"USGS": synthetic})
        self.assertNotIn("Water", dry["Manifest"])
        self.assertNotEqual(dry["Manifest"]["Id"], bundle["Manifest"]["Id"])
        for pack in bundle["Packs"].values():
            for tile in pack["Tiles"]:
                self.assertEqual(tile["Grid"]["Attribution"], bundle["Manifest"]["Attribution"])

    def test_multipolygon_fragments_preserve_island_and_suppress_members(self):
        hole = [(-100, -100), (100, -100), (100, 100), (-100, 100), (-100, -100)]
        relation = {"type": "relation", "id": 9, "tags": {"type": "multipolygon", "natural": "water"}, "members": [
            {"type": "way", "ref": 1, "role": "outer", "geometry": coordinates(SQUARE[:3])},
            {"type": "way", "ref": 2, "role": "outer", "geometry": coordinates(list(reversed(SQUARE[2:])))},
            {"type": "way", "ref": 3, "role": "inner", "geometry": coordinates(hole)},
        ]}
        layer = water.prepare(REQUEST, synthetic(REQUEST)[0], "Test", payload(relation, way(1, SQUARE)))
        self.assertEqual(len(layer["Bodies"]), 1)
        faces = layer["Bodies"][0]["Triangles"]
        geometry = unary_union([Polygon(list(zip(face[::2], face[1::2]))) for face in faces])
        self.assertAlmostEqual(geometry.area, 1200 ** 2 - 200 ** 2)
        self.assertFalse(geometry.covers(Point(0, 0)))

    def test_sub_grid_lakes_use_bilinear_height_and_filters_are_explicit(self):
        tiny = [(11, 12), (23, 12), (23, 26), (11, 26), (11, 12)]
        outside = [(3700, 0), (4100, 0), (4100, 400), (3700, 400), (3700, 0)]
        layer = water.prepare(REQUEST, synthetic(REQUEST)[0], "Test", payload(
            way(1, tiny), way(2, SQUARE, water="river"), way(3, SQUARE, intermittent="yes"), way(4, outside)))
        self.assertEqual(len(layer["Bodies"]), 1)
        self.assertEqual(layer["Bodies"][0]["SampleCount"], 0)
        self.assertEqual(layer["Bodies"][0]["Height"], 1022.55)
        self.assertEqual(layer["Skipped"][0]["Id"], "way/4")

    def test_partial_outage_and_invalid_geometry_never_become_empty_ready_water(self):
        for document in (b"{}", b'{"elements":[],"remark":"timeout"}', b"invalid",
                         payload(way(1, SQUARE[:-1])), payload(way(1, SQUARE), way(2, SQUARE))):
            with self.assertRaises(ProviderError):
                water.prepare(REQUEST, synthetic(REQUEST)[0], "Test", document)
        with patch.object(water, "download", side_effect=ProviderError("offline")):
            with self.assertRaises(ProviderError):
                prepare.prepare(REQUEST, {"USGS": synthetic})
        empty = water.prepare(REQUEST, synthetic(REQUEST)[0], "Test", payload())
        self.assertEqual(empty["Bodies"], [])

    def test_geometry_work_and_download_are_bounded(self):
        samples = numpy.full((67, 67), 1700.0)
        with patch.object(water, "MAX_TRIANGLES", 1):
            with self.assertRaises(ProviderError):
                water.prepare(REQUEST, samples, "Test", payload(way(1, SQUARE)))
        with self.assertRaises(ProviderError):
            water.prepare(REQUEST, samples, "Test", payload(*[way(index, SQUARE) for index in range(513)]))


if __name__ == "__main__":
    unittest.main()
