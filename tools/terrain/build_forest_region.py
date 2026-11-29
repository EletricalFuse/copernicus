"""Validate OSM woodland geometry and stage a compact, deterministic canopy mask.

Requires Shapely/numpy in a workspace-only environment. Masks sample the exact
seeded 8 m placement points; union removes shared/overlapping woodland edges,
while valid multipolygon holes remain clear. No terrain/backend writes occur.
"""
import hashlib
import json
import math
from pathlib import Path
import numpy as np
import shapely
from shapely.geometry import Polygon, MultiPolygon, box
from build_forest_patch import lua


def rings(parts):
    pending = list(parts)
    result = []
    while pending:
        ring = list(pending.pop())
        while ring[-1] != ring[0]:
            matches = [(i, p, False) for i, p in enumerate(pending) if p[0] == ring[-1]]
            matches += [(i, p, True) for i, p in enumerate(pending) if p[-1] == ring[-1]]
            if len(matches) != 1:
                raise ValueError('Incomplete or ambiguous ring')
            i, part, reverse = matches[0]
            pending.pop(i)
            ring.extend((list(reversed(part)) if reverse else part)[1:])
        if len(ring) < 4:
            raise ValueError('Degenerate ring')
        result.append(ring)
    return result


def geometry(element):
    def coords(points):
        result = []
        for p in points:
            if not p or not math.isfinite(p['lat']) or not math.isfinite(p['lon']):
                raise ValueError('Invalid point')
            result.append((math.radians(p['lon']-7.727)*6371008.8*math.cos(math.radians(46.498)),
                           math.radians(46.498-p['lat'])*6371008.8))
        if not result:
            raise ValueError('Missing geometry')
        return result
    if element['type'] == 'way':
        return Polygon(rings([coords(element.get('geometry', []))])[0])
    outer, inner = [], []
    for member in element.get('members', []):
        if member.get('role', '') not in ('', 'outer', 'inner'):
            continue
        if member['type'] != 'way':
            raise ValueError('Unsupported nested member')
        (inner if member.get('role') == 'inner' else outer).append(coords(member.get('geometry', [])))
    shells = rings(outer)
    holes = [[] for _ in shells]
    for ring in rings(inner):
        owners = [i for i, shell in enumerate(shells) if Polygon(shell).covers(Polygon(ring))]
        if len(owners) != 1:
            raise ValueError('Hole ownership invalid')
        holes[owners[0]].append(ring)
    if not shells:
        raise ValueError('Missing outer shell')
    return MultiPolygon([Polygon(shell, holes[i]) for i, shell in enumerate(shells)])


def random(columns, rows, seed, channel):
    c, r = columns.astype(np.uint32), rows.astype(np.uint32)
    v = c ^ ((r << np.uint32(16)) | (r >> np.uint32(16))) ^ np.uint32(seed) ^ np.uint32(channel*7919)
    v ^= v << np.uint32(13); v ^= v >> np.uint32(17); v ^= v << np.uint32(5)
    v += v << np.uint32(10); v ^= v >> np.uint32(6)
    v += v << np.uint32(3); v ^= v >> np.uint32(11); v += v << np.uint32(15)
    return v.astype(np.float64)/4294967296


def build(document):
    elements = document['elements']
    relations = [e for e in elements if e['type']=='relation']
    members = {m['ref'] for e in relations for m in e.get('members', []) if m['type']=='way'}
    polygons, accepted, omitted = [], [], []
    for e in sorted(elements, key=lambda e: (e['type']!='relation', e['id'])):
        tags = e.get('tags', {})
        if tags.get('natural') != 'wood' and tags.get('landuse') != 'forest':
            continue
        if e['type']=='way' and e['id'] in members:
            continue
        try:
            shape = geometry(e)
            if shape.is_empty or not shape.is_valid or shape.area < 1:
                raise ValueError('Invalid woodland topology')
            polygons.append(shape)
            accepted.append(f"{e['type']}/{e['id']}")
        except (ValueError, KeyError, TypeError) as error:
            omitted.append({'Id':f"{e['type']}/{e['id']}", 'Reason':str(error)})
    assert polygons, 'No valid forest polygons'
    woodland = shapely.union_all(polygons).intersection(box(-21120,-21120,21120,21120))
    interior = woodland.buffer(-8)
    shapely.prepare(woodland); shapely.prepare(interior)
    records = []
    columns, rows = np.meshgrid(np.arange(240), np.arange(240))
    for row in range(-11,11):
        for column in range(-11,11):
            x, z = min(max(0,column*1920),(column+1)*1920), min(max(0,row*1920),(row+1)*1920)
            if x*x+z*z > 20000**2:
                continue
            cc, rr = columns+column*240, rows+row*240
            xx=(cc+0.4+0.2*random(cc,rr,1,31))*8
            zz=(rr+0.4+0.2*random(cc,rr,1,32))*8
            inside = shapely.contains_xy(woodland,xx,zz) & (xx*xx+zz*zz<=20000**2)
            if not inside.any():
                continue
            deep=shapely.contains_xy(interior,xx,zz)
            mask=np.where(inside,np.where(deep,3,2),0).astype(np.uint8)
            encoded=[]
            for r in range(240):
                line=[r]
                a=0
                while a<240:
                    kind=int(mask[r,a]); b=a+1
                    while b<240 and mask[r,b]==kind: b+=1
                    if kind: line.extend([a,b-1,kind])
                    a=b
                if len(line)>1: encoded.append(line)
            records.append({'Name':f'Tile_{column}_{row}', 'MinX':column*1920,'MinZ':row*1920,
                            'Size':1920,'Count':int(inside.sum()),'Rows':encoded})
        print(f'Staged forest mask row {row}', flush=True)
    metadata={'Version':1,'Latitude':46.498,'Longitude':7.727,'RadiusMeters':20000,'Seed':1,
              'SpacingMeters':8,'EdgeBandMeters':8,'ForestFeatures':len(accepted),
              'AreaMeters2':round(woodland.area,2),'PotentialTrees':sum(t['Count'] for t in records),
              'TileCount':len(records),'Omitted':omitted,
              'Attribution':'OpenStreetMap contributors, ODbL 1.0; https://www.openstreetmap.org/copyright',
              'SourceUrl':'https://overpass.osm.ch/api/interpreter'}
    metadata['Id']=hashlib.sha256(json.dumps({'Metadata':metadata,'Tiles':records},sort_keys=True).encode()).hexdigest()
    return metadata, records


if __name__=='__main__':
    document=json.loads(Path('resources/terrain/alps-forests-20km-source.json').read_text())
    assert not document.get('remark'), document.get('remark')
    metadata, records=build(document)
    Path('resources/terrain/alps-forests-20km.json').write_text(json.dumps({'Metadata':metadata,'Tiles':records},separators=(',',':')))
    names=[]
    for index, record in enumerate(records):
        name=f'ForestRegionTile{index+1}'
        Path(f'ReplicatedStorage/EarthShared/{name}.luau').write_text('--!strict\nreturn '+lua(record)+'\n')
        names.append(name)
    source='--!strict\nlocal Data='+lua(metadata)+'\nData.Tiles={}\n'
    for name in names: source+=f'table.insert(Data.Tiles,require(script.Parent.{name}))\n'
    source+='return table.freeze(Data)\n'
    Path('ReplicatedStorage/EarthShared/ForestRegionData.luau').write_text(source)
    print(json.dumps({k:v for k,v in metadata.items() if k!='Omitted'}),flush=True)
    print('Omitted invalid/incomplete features:',len(metadata['Omitted']),flush=True)
