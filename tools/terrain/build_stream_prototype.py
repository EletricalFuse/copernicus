"""Build an immutable, bounded OSM stream layer for the Roblox prototype.

Consumes an offline Overpass `out body geom` response. No credentials or backend
writes are involved. Permanent tunnels retain graph connectivity without ribbons.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path


def clip_circle(a, b, radius):
    dx, dz = b[0] - a[0], b[1] - a[1]
    aa = dx * dx + dz * dz
    if aa < 1e-8:
        return None
    bb, cc = 2 * (a[0] * dx + a[1] * dz), a[0] ** 2 + a[1] ** 2 - radius ** 2
    disc = bb * bb - 4 * aa * cc
    if disc < 0:
        return None
    root = math.sqrt(disc)
    lo, hi = max(0, (-bb - root) / (2 * aa)), min(1, (-bb + root) / (2 * aa))
    return (lo, hi) if hi - lo > 1e-8 else None


def build(document, latitude=46.498, longitude=7.727, radius=2000):
    assert radius in (2000, 5000, 10000, 20000), 'Unsupported stream test radius'
    nodes, edges, connections, seen, skipped = [], [], [], {}, []
    visible_node_count = None

    def project(point):
        return (math.radians(point['lon'] - longitude) * 6371008.8 * math.cos(math.radians(latitude)),
                math.radians(latitude - point['lat']) * 6371008.8)

    def node(key, point):
        if key not in seen:
            seen[key] = len(nodes) + 1
            nodes.append([key, round(point[0], 4), round(point[1], 4)])
        return seen[key]

    # Keep visible node/edge order unchanged; hidden geometry is appended afterwards.
    ways = sorted(document.get('elements', []), key=lambda entry: (
        entry.get('tags', {}).get('tunnel') not in (None, 'no'), entry['id']))
    for way in ways:
        tags = way.get('tags', {})
        if tags.get('waterway') not in ('river', 'stream'):
            continue
        identity = f"way/{way['id']}"
        if tags.get('intermittent') == 'yes' or tags.get('seasonal') not in (None, 'no'):
            skipped.append(identity)
            continue
        hidden = tags.get('tunnel') not in (None, 'no')
        if hidden and visible_node_count is None:
            visible_node_count = len(nodes)
        points = [project(point) for point in way.get('geometry', [])]
        ids = way.get('nodes', [])
        if len(ids) != len(points):
            raise ValueError('Source node IDs are required for reliable connectivity')
        estimated = False
        try:
            width = float(str(tags['width']).removesuffix(' m'))
            if not math.isfinite(width) or width <= 0 or width > 100:
                raise ValueError('Invalid width')
        except (KeyError, ValueError):
            width, estimated = (8 if tags['waterway'] == 'river' else 2), True
        # A deliberate display minimum keeps sub-metre streams visible in the prototype.
        width = max(2, width)
        for index, (a, b) in enumerate(zip(points, points[1:])):
            clipped = clip_circle(a, b, radius)
            if clipped is None:
                continue
            lo, hi = clipped
            start = (a[0] + (b[0] - a[0]) * lo, a[1] + (b[1] - a[1]) * lo)
            end = (a[0] + (b[0] - a[0]) * hi, a[1] + (b[1] - a[1]) * hi)
            first = node(f"node/{ids[index]}" if lo == 0 else f"clip/{way['id']}/{index}/a", start)
            second = node(f"node/{ids[index + 1]}" if hi == 1 else f"clip/{way['id']}/{index}/b", end)
            if first != second:
                if hidden:
                    connections.append([first, second, round(math.dist(start, end), 4), identity])
                else:
                    edges.append([first, second, width, identity, estimated])
    node_budget, edge_budget = {2000: (4096, 2048), 5000: (8192, 8192), 10000: (16384, 16384), 20000: (65536, 65536)}[radius]
    assert len(nodes) <= node_budget and len(edges) + len(connections) <= edge_budget, 'Stream prototype source budget exceeded'
    source = json.dumps(document, sort_keys=True, separators=(',', ':')).encode()
    result = dict(Version=2, Generator='stream-ribbon-v2', Latitude=latitude, Longitude=longitude,
                  RadiusMeters=radius, MinimumDisplayWidthMeters=2, Nodes=nodes, Edges=edges,
                  Connections=connections, VisibleNodeCount=len(nodes) if visible_node_count is None else visible_node_count,
                  Skipped=skipped, SourceSha256=hashlib.sha256(source).hexdigest(),
                  Source=document.get('SourceUrl', 'https://overpass-api.de/api/interpreter'),
                  RetrievedUtc=document.get('RetrievedUtc', document.get('osm3s', {}).get('timestamp_osm_base', 'Unknown')),
                  Attribution='OpenStreetMap contributors, ODbL 1.0; https://www.openstreetmap.org/copyright')
    result['Id'] = hashlib.sha256(json.dumps(result, sort_keys=True, separators=(',', ':')).encode()).hexdigest()
    return result


def lua(value):
    if isinstance(value, dict):
        return '{' + ','.join(f'{key}={lua(item)}' for key, item in value.items()) + '}'
    if isinstance(value, list):
        return '{' + ','.join(lua(item) for item in value) + '}'
    if isinstance(value, bool):
        return 'true' if value else 'false'
    return json.dumps(value)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--radius', type=int, choices=(2000, 5000, 10000, 20000), default=2000)
    args = parser.parse_args()
    layer = build(json.loads(args.source.read_text(encoding='utf-8-sig')), radius=args.radius)
    header = f'--!strict\n-- Generated immutable {args.radius / 1000:g} km OSM stream prototype. See build_stream_prototype.py.\n'
    if args.radius >= 10000:
        small = {key: value for key, value in layer.items() if key not in ('Nodes', 'Edges')}
        small.update(Nodes=[], Edges=[])
        source = header + 'local Layer = ' + lua(small) + '\n'
        for field in ('Nodes', 'Edges'):
            for start in range(0, len(layer[field]), 1000):
                name = f'{args.output.stem}{field}{start // 1000 + 1}'
                args.output.with_name(name + '.luau').write_text(header + 'return ' + lua(layer[field][start:start + 1000]) + '\n')
                source += f'for _, Value in require(script.Parent.{name}) do table.insert(Layer.{field}, Value) end\n'
        args.output.write_text(source + 'return Layer\n')
    else:
        args.output.write_text(header + 'return ' + lua(layer) + '\n')
    args.output.with_suffix('.json').write_text(json.dumps(layer, indent=2))
    print(f"Layer {layer['Id'][:12]}: {len(layer['Nodes'])} nodes, {len(layer['Edges'])} edges, {len(layer['Skipped'])} excluded ways")
