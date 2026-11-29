"""Stage one complete OSM woodland way for the dense canopy experiment.

Consumes a bounded OSM map JSON extract, without runtime HTTP or terrain jobs.
Multipolygon members are excluded: a single-way prototype must not erase holes.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path


def build(document, latitude=46.498, longitude=7.727):
    nodes = {e['id']: e for e in document['elements'] if e['type'] == 'node'}
    members = {m['ref'] for e in document['elements'] if e['type'] == 'relation'
               for m in e.get('members', []) if m['type'] == 'way'}
    candidates = []
    for e in document['elements']:
        tags = e.get('tags', {})
        if e['type'] != 'way' or e['id'] in members:
            continue
        if tags.get('natural') != 'wood' and tags.get('landuse') != 'forest':
            continue
        ids = e.get('nodes', [])
        if len(ids) < 4 or len(ids) > 2000 or ids[0] != ids[-1] or not all(i in nodes for i in ids):
            continue
        ring = []
        for i in ids[:-1]:
            n = nodes[i]
            x = math.radians(n['lon'] - longitude) * 6371008.8 * math.cos(math.radians(latitude))
            z = math.radians(latitude - n['lat']) * 6371008.8
            assert math.isfinite(x) and math.isfinite(z)
            ring.append([round(x, 4), round(z, 4)])
        area = abs(sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(ring, ring[1:]+ring[:1]))) / 2
        if not 30000 <= area <= 250000 or max(abs(v) for p in ring for v in p) > 4000:
            continue
        centre = [sum(p[k] for p in ring)/len(ring) for k in (0,1)]
        score = (tags.get('leaf_type') != 'needleleaved', math.hypot(*centre), e['id'])
        candidates.append((score, e, ring, area))
    assert candidates, 'No complete suitable woodland way; do not invent a mapped boundary'
    _, element, ring, area = min(candidates, key=lambda c: c[0])
    layer = {'Version': 1, 'Latitude': latitude, 'Longitude': longitude,
             'OsmId': f"way/{element['id']}", 'Tags': element.get('tags', {}),
             'AreaMeters2': round(area, 2), 'Outer': ring, 'Holes': [],
             'Bounds': [min(p[0] for p in ring), min(p[1] for p in ring),
                        max(p[0] for p in ring), max(p[1] for p in ring)],
             'Attribution': 'OpenStreetMap contributors, ODbL 1.0; https://www.openstreetmap.org/copyright',
             'SourceUrl': 'https://api.openstreetmap.org/api/0.6/map.json?bbox=7.717,46.490,7.737,46.505'}
    layer['Id'] = hashlib.sha256(json.dumps(layer, sort_keys=True).encode()).hexdigest()
    return layer


def lua(value):
    if isinstance(value, dict):
        return '{' + ','.join('['+json.dumps(k)+']='+lua(v) for k,v in value.items()) + '}'
    if isinstance(value, list):
        return '{' + ','.join(lua(v) for v in value) + '}'
    return json.dumps(value)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('source', type=Path)
    args = parser.parse_args()
    patch = build(json.loads(args.source.read_text(encoding='utf-8-sig')))
    Path('resources/terrain/alps-forest-patch.json').write_text(json.dumps(patch, indent=2)+'\n')
    Path('ReplicatedStorage/EarthShared/ForestPatchData.luau').write_text(
        '--!strict\n-- One mapped forest patch; OSM attribution and immutable identity below.\nreturn '+lua(patch)+'\n')
    print(patch['OsmId'], patch['AreaMeters2'], 'm2', len(patch['Outer']), 'vertices')
