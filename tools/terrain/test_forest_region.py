"""Offline checks of real OSM geometry against the staged regional masks."""
import json
import unittest
from pathlib import Path
import numpy as np
import shapely
from shapely.geometry import Polygon
from build_forest_region import geometry, rings, random


class ForestRegionTests(unittest.TestCase):
    def test_jitter_hash_agrees_with_runtime_fixture(self):
        for col, row, x, z in json.loads(Path('tests/luau/fixtures/forest_hash.json').read_text()):
            self.assertEqual(random(np.array([col]), np.array([row]), 1, 31)[0], x)
            self.assertEqual(random(np.array([col]), np.array([row]), 1, 32)[0], z)

    def test_stitch_reversed_segments_and_reject_incomplete(self):
        square = rings([[(0, 0), (1, 0), (1, 1)], [(0, 0), (0, 1), (1, 1)]])
        self.assertEqual(Polygon(square[0]).area, 1)
        with self.assertRaises(ValueError):
            rings([[(0, 0), (1, 0), (1, 1)]])

    def test_holes_and_overlaps_keep_real_boundary(self):
        def points(values):
            return [{'lon': 7.727 + x * .0001, 'lat': 46.498 + y * .0001} for x, y in values]
        outer = [(0, 0), (10, 0), (10, 10), (0, 10), (0, 0)]
        inner = [(4, 4), (6, 4), (6, 6), (4, 6), (4, 4)]
        shape = geometry({'type': 'relation', 'members': [
            {'type': 'way', 'role': 'outer', 'geometry': points(outer)},
            {'type': 'way', 'role': 'inner', 'geometry': points(inner)}]})
        self.assertEqual(len(shape.geoms[0].interiors), 1)
        self.assertLess(shape.area, Polygon(shape.geoms[0].exterior).area)
        union = shapely.union_all([Polygon([(0, 0), (20, 0), (20, 20), (0, 20)]),
                                    Polygon([(10, 0), (30, 0), (30, 20), (10, 20)])])
        self.assertTrue(shapely.contains_xy(union.buffer(-8), 15, 10))

    def test_all_staged_cells_match_validated_real_osm(self):
        staged = json.loads(Path('resources/terrain/alps-forests-20km.json').read_text())
        source = json.loads(Path('resources/terrain/alps-forests-20km-source.json').read_text())
        omitted = {item['Id'] for item in staged['Metadata']['Omitted']}
        members = {m['ref'] for e in source['elements'] if e['type'] == 'relation'
                   for m in e.get('members', []) if m['type'] == 'way'}
        shapes = []
        for item in source['elements']:
            tags = item.get('tags', {})
            if tags.get('natural') != 'wood' and tags.get('landuse') != 'forest':
                continue
            if f"{item['type']}/{item['id']}" in omitted or item['type'] == 'way' and item['id'] in members:
                continue
            shape = geometry(item)
            self.assertTrue(shape.is_valid)
            shapes.append(shape)
        self.assertEqual(len(shapes), staged['Metadata']['ForestFeatures'])
        forest = shapely.union_all(shapes)
        interior = forest.buffer(-8)
        shapely.prepare(forest); shapely.prepare(interior)
        total = 0
        for tile in staged['Tiles']:
            columns, rows, kinds = [], [], []
            for line in tile['Rows']:
                for i in range(1, len(line), 3):
                    count = line[i+1] - line[i] + 1
                    columns.extend(range(line[i] + tile['MinX']//8, line[i+1] + tile['MinX']//8 + 1))
                    rows.extend([line[0] + tile['MinZ']//8] * count)
                    kinds.extend([line[i+2]] * count)
            cc, rr = np.array(columns), np.array(rows)
            xx = (cc + .4 + .2 * random(cc, rr, 1, 31)) * 8
            zz = (rr + .4 + .2 * random(cc, rr, 1, 32)) * 8
            self.assertTrue(shapely.contains_xy(forest, xx, zz).all(), tile['Name'])
            self.assertTrue(np.array_equal(shapely.contains_xy(interior, xx, zz), np.array(kinds) == 3), tile['Name'])
            self.assertTrue((xx*xx + zz*zz <= 20000**2).all())
            self.assertEqual(len(cc), tile['Count'])
            total += len(cc)
        self.assertEqual(total, 3288152)


if __name__ == '__main__':
    unittest.main()
