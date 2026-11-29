import datetime
import hashlib
import json
import math
import urllib.parse
import urllib.request

import numpy
import shapely
from shapely.geometry import Polygon, MultiPolygon, box

import contract
from providers import ProviderError


ENDPOINT = "https://overpass-api.de/api/interpreter"
ATTRIBUTION = "Water map data: OpenStreetMap contributors, ODbL 1.0; https://www.openstreetmap.org/copyright"
MAX_BYTES = 8 * 1024 * 1024
MAX_TRIANGLES = 512
HEIGHT_METHOD = "Same DEM snapshot: median interior samples, bilinear representative point for sub-grid lakes"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *arguments):
        raise ProviderError("Unexpected water source redirect")


def download(request):
    west, south, east, north = contract.bounds(request)
    bounds = f"({south:.8f},{west:.8f},{north:.8f},{east:.8f})"
    query = '[out:json][timeout:25][maxsize:16777216];('
    for selector in ('["natural"="water"]', '["landuse"="reservoir"]'):
        query += f"way{selector}{bounds};relation[\"type\"=\"multipolygon\"]{selector}{bounds};"
    query += ");out body geom;"
    message = urllib.request.Request(ENDPOINT, data=urllib.parse.urlencode({"data": query}).encode(), headers={
        "User-Agent": "Copernicus-Terrain-Lake-Prototype/0.1", "Content-Type": "application/x-www-form-urlencoded",
    })
    try:
        with urllib.request.build_opener(NoRedirect()).open(message, timeout=40) as response:
            payload = response.read(MAX_BYTES + 1)
    except (OSError, TimeoutError) as error:
        raise ProviderError(f"Water source unavailable: {type(error).__name__}") from error
    if len(payload) > MAX_BYTES:
        raise ProviderError("Water source exceeds the download budget")
    return payload


def supported(element):
    tags = element.get("tags", {})
    return (tags.get("natural") == "water" or tags.get("landuse") == "reservoir") and (
        tags.get("water", "lake") in ("lake", "pond", "reservoir")
        and tags.get("intermittent") != "yes" and not tags.get("waterway"))


def coordinates(geometry, request):
    if not isinstance(geometry, list) or len(geometry) < 2 or len(geometry) > 20000:
        raise ProviderError("Missing or oversized water geometry")
    result = []
    for point in geometry:
        latitude, longitude = point["lat"], point["lon"]
        if not all(isinstance(value, (float, int)) and math.isfinite(value) for value in (latitude, longitude)):
            raise ProviderError("Invalid water coordinate")
        east = math.radians(longitude - request["LongitudeE6"] / 1e6) * contract.EARTH_RADIUS * math.cos(
            math.radians(request["LatitudeE6"] / 1e6))
        south = math.radians(request["LatitudeE6"] / 1e6 - latitude) * contract.EARTH_RADIUS
        if abs(east) > 200000 or abs(south) > 200000:
            raise ProviderError("Water body exceeds the prototype geometry extent")
        result.append((round(east, 2), round(south, 2)))
    return result


def rings(parts):
    remaining = list(parts)
    result = []
    while remaining:
        ring = list(remaining.pop())
        while ring[-1] != ring[0]:
            for index, part in enumerate(remaining):
                if part[0] == ring[-1]:
                    ring.extend(part[1:])
                    remaining.pop(index)
                    break
                if part[-1] == ring[-1]:
                    ring.extend(list(reversed(part))[1:])
                    remaining.pop(index)
                    break
            else:
                raise ProviderError("Incomplete water ring; refusing partial lake geometry")
        if len(ring) < 4:
            raise ProviderError("Degenerate water ring")
        result.append(ring)
    return result


def polygon(element, request):
    if element["type"] == "way":
        outer = rings([coordinates(element.get("geometry"), request)])
        inner = []
    else:
        outer_parts, inner_parts = [], []
        for member in element.get("members", []):
            role = member.get("role", "")
            if role not in ("", "outer", "inner"):
                continue
            if member.get("type") != "way":
                raise ProviderError("Nested or incomplete water relation is unsupported")
            (inner_parts if role == "inner" else outer_parts).append(coordinates(member.get("geometry"), request))
        outer, inner = rings(outer_parts), rings(inner_parts)
    if not outer:
        raise ProviderError("Water geometry is missing its outer boundary")
    shells = [Polygon(ring) for ring in outer]
    holes = [[] for _ in shells]
    for ring in inner:
        owners = [index for index, shell in enumerate(shells) if shell.covers(Polygon(ring))]
        if len(owners) != 1:
            raise ProviderError("Invalid water island ownership")
        holes[owners[0]].append(ring)
    polygons = [Polygon(ring, holes[index]) for index, ring in enumerate(outer)]
    geometry = MultiPolygon(polygons) if len(polygons) > 1 else polygons[0]
    if not geometry.is_valid or geometry.is_empty:
        raise ProviderError("Invalid water polygon; refusing to guess its topology")
    return geometry


def level(geometry, samples, request):
    spacing = contract.spacing(request)
    origin = -contract.extent(request) - spacing
    axis = origin + numpy.arange(samples.shape[0]) * spacing
    east, south = numpy.meshgrid(axis, axis)
    interior = geometry.buffer(-spacing / 2)
    if interior.is_empty:
        interior = geometry
    values = samples[shapely.contains_xy(interior, east, south)]
    if values.size:
        return round(float(numpy.median(values)), 2), int(values.size), round(float(numpy.ptp(values)), 2)
    point = geometry.representative_point()
    horizontal = (point.x - origin) / spacing
    vertical = (point.y - origin) / spacing
    column, row = math.floor(horizontal), math.floor(vertical)
    fraction_x, fraction_z = horizontal - column, vertical - row
    height = ((samples[row, column] * (1 - fraction_x) + samples[row, column + 1] * fraction_x) * (1 - fraction_z)
              + (samples[row + 1, column] * (1 - fraction_x) + samples[row + 1, column + 1] * fraction_x) * fraction_z)
    return round(float(height), 2), 0, 0


def prepare(request, samples, datum, payload=None):
    budget_scale = max(1, request["RadiusMeters"] // 2000)
    payload = download(request) if payload is None else payload
    try:
        document = json.loads(payload)
        if not isinstance(document.get("elements"), list) or document.get("remark"):
            raise ProviderError("Incomplete water source response")
        elements = document["elements"]
        if len(elements) > 512 * budget_scale:
            raise ProviderError("Too many water source objects")
        selected = [element for element in elements if element.get("type") in ("way", "relation") and supported(element)]
        members = {member["ref"] for element in selected if element["type"] == "relation"
                   for member in element.get("members", []) if member.get("type") == "way"}
        selected = [element for element in selected if element["type"] != "way" or element["id"] not in members]
        extent = contract.extent(request)
        coverage = box(-extent, -extent, extent, extent)
        bodies, skipped, geometries = [], [], []
        triangle_count = 0
        for element in sorted(selected, key=lambda item: (item["type"], item["id"])):
            identity = f"{element['type']}/{element['id']}"
            geometry = polygon(element, request)
            if not coverage.covers(geometry):
                skipped.append({"Id": identity, "Reason": "Full body extends outside this DEM footprint"})
                continue
            if geometry.area < 50:
                skipped.append({"Id": identity, "Reason": "Below 50 square meter prototype area limit"})
                continue
            geometry = shapely.set_precision(geometry.simplify(5, preserve_topology=True), 0.01)
            if geometry.is_empty or not geometry.is_valid:
                raise ProviderError("Water simplification produced invalid geometry")
            overlap = next((index for index, other in enumerate(geometries)
                            if geometry.intersection(other).area > 0.01), None)
            if overlap is not None:
                if request["RadiusMeters"] == 2000:
                    raise ProviderError("Overlapping water bodies need explicit resolution")
                skipped.append({"Id": identity, "Reason": "Overlapping source geometry; retained " + bodies[overlap]["Id"]})
                continue
            geometries.append(geometry)
            height, sample_count, spread = level(geometry, samples, request)
            faces = shapely.constrained_delaunay_triangles(geometry)
            if abs(sum(face.area for face in faces.geoms) - geometry.area) > 0.01:
                raise ProviderError("Water triangulation does not cover its polygon")
            triangles = []
            for face in faces.geoms:
                points = list(face.exterior.coords)[:3]
                first, second, third = points
                if (second[0] - first[0]) * (third[1] - first[1]) - (second[1] - first[1]) * (third[0] - first[0]) < 0:
                    points[1], points[2] = points[2], points[1]
                triangles.append([round(value, 2) for point in points for value in point])
            triangles.sort()
            triangle_count += len(triangles)
            bodies.append({"Id": identity, "Height": height, "SampleCount": sample_count,
                           "HeightSpreadMeters": spread, "Triangles": triangles})
            if triangle_count > MAX_TRIANGLES * budget_scale or len(bodies) > 32 * budget_scale:
                raise ProviderError("Lake geometry exceeds the first prototype budget")
        if len(skipped) > 64 * budget_scale:
            raise ProviderError("Too many omitted water bodies")
        return {
            "Version": 1, "Mode": "Lakes", "Provider": "OpenStreetMap", "Source": ENDPOINT,
            "SourceSha256": hashlib.sha256(payload).hexdigest(), "GeometrySha256": contract.digest(bodies),
            "RetrievedUtc": datetime.datetime.now(datetime.timezone.utc).isoformat(), "Attribution": ATTRIBUTION,
            "VerticalDatum": datum, "HeightMethod": HEIGHT_METHOD, "Bodies": bodies, "Skipped": skipped,
        }
    except (KeyError, TypeError, ValueError, shapely.errors.GEOSException) as error:
        raise ProviderError(f"Invalid water data: {type(error).__name__}") from error
