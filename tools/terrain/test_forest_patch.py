import json
import unittest
from pathlib import Path
from build_forest_patch import build


class ForestPatchTests(unittest.TestCase):
    def test_real_source_reproduces_staged_patch(self):
        source = json.loads(Path('resources/terrain/alps-forest-patch-source.json').read_text(encoding='utf-8-sig'))
        staged = json.loads(Path('resources/terrain/alps-forest-patch.json').read_text())
        self.assertEqual(build(source), staged)
        self.assertEqual(staged['Tags']['leaf_type'], 'needleleaved')
        self.assertEqual(staged['OsmId'], 'way/228392241')
        self.assertEqual(staged['Holes'], [])

    def test_incomplete_and_relation_member_ways_are_not_staged(self):
        source = json.loads(Path('resources/terrain/alps-forest-patch-source.json').read_text(encoding='utf-8-sig'))
        way = next(e for e in source['elements'] if e['type']=='way' and e['id']==228392241)
        nodes = [e for e in source['elements'] if e['type']=='node' and e['id'] in way['nodes']]
        missing = {'elements': nodes[1:] + [way]}
        with self.assertRaises(AssertionError):
            build(missing)
        member = {'elements': nodes + [way, {'type':'relation', 'members':[{'type':'way', 'ref':way['id']}]}]}
        with self.assertRaises(AssertionError):
            build(member)
        broken = dict(way, nodes=way['nodes'][:-1])
        with self.assertRaises(AssertionError):
            build({'elements':nodes+[broken]})


if __name__ == '__main__':
    unittest.main()
