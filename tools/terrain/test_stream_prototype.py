import unittest
from build_stream_prototype import build, clip_circle


class StreamPrototypeTests(unittest.TestCase):
    def test_expanded_radius_and_unsupported_stage(self):
        source = dict(elements=[dict(id=1, nodes=[1, 2], tags={'waterway':'stream'},
            geometry=[dict(lat=46.498, lon=7.757), dict(lat=46.498, lon=7.787)])])
        self.assertEqual(len(build(source, radius=2000)['Edges']), 0)
        self.assertEqual(len(build(source, radius=5000)['Edges']), 1)
        self.assertEqual(build(source, radius=10000)['RadiusMeters'], 10000)
        self.assertEqual(build(source, radius=20000)['RadiusMeters'], 20000)
        self.assertNotEqual(build(source, radius=2000)['Id'], build(source, radius=5000)['Id'])
        with self.assertRaises(AssertionError):
            build(source, radius=30000)

    def test_clip_keeps_crossing_stream_and_discards_outside(self):
        self.assertEqual(clip_circle((-3000, 0), (3000, 0), 2000), (1 / 6, 5 / 6))
        self.assertIsNone(clip_circle((-3000, 3000), (3000, 3000), 2000))
        self.assertIsNone(clip_circle((0, 0), (0, 0), 2000))

    def test_node_connectivity_filtering_width_and_identity(self):
        def way(identity, nodes, tags=None):
            return dict(id=identity, nodes=nodes, tags=dict(waterway='stream', **(tags or {})),
                        geometry=[dict(lat=46.498, lon=7.727 + node * 0.0001) for node in nodes])
        source = dict(elements=[way(1, [1, 2], {'width': '0.5'}), way(2, [2, 3]),
                               way(3, [3, 4], {'intermittent': 'yes'}), way(4, [4, 5], {'tunnel': 'culvert'})])
        result = build(source)
        self.assertEqual(len(result['Nodes']), 5)
        self.assertEqual(result['VisibleNodeCount'], 3)
        self.assertEqual(len(result['Connections']), 1)
        self.assertEqual(len(result['Edges']), 2)
        self.assertEqual(result['Edges'][0][1], result['Edges'][1][0])
        self.assertEqual(result['Edges'][0][2], 2)
        self.assertEqual(result['Skipped'], ['way/3'])
        self.assertEqual(result, build(source))

    def test_culvert_joins_visible_source_nodes_without_surface_edge(self):
        def way(identity, nodes, tags=None):
            return dict(id=identity, nodes=nodes, tags=dict(waterway='stream', **(tags or {})),
                        geometry=[dict(lat=46.498, lon=7.727 + node * 0.0001) for node in nodes])
        source = dict(elements=[way(1, [1, 2]), way(2, [2, 3, 4], {'tunnel':'culvert'}), way(3, [4, 5])])
        result = build(source)
        self.assertEqual(len(result['Edges']), 2)
        self.assertEqual(len(result['Connections']), 2)
        self.assertEqual(result['Edges'][0][1], result['Connections'][0][0])
        self.assertEqual(result['Edges'][1][0], result['Connections'][1][1])
        self.assertGreater(result['Connections'][0][2], 0)
        self.assertEqual(result['VisibleNodeCount'], 4)


if __name__ == '__main__':
    unittest.main()
