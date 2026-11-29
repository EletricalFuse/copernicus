import hashlib
import json
import math


PIPELINE = "earth-elevation-v2-1"
WATER_PIPELINE = "earth-lakes-v1"
APPEARANCE_PIPELINE = "earth-appearance-v1"
CHUNK = 1920
SPACING = 120
RADII = (2000, 5000, 10000, 20000)
EARTH_RADIUS = 6378137


def encode(document):
    return json.dumps(document, separators=(",", ":"), sort_keys=True, allow_nan=False).encode()


def digest(document):
    return hashlib.sha256(encode(document)).hexdigest()


def validate(document):
    fields = {"LatitudeE6", "LongitudeE6", "RadiusMeters", "ElevationProvider"}
    if isinstance(document, dict) and "AppearanceMode" in document:
        fields.add("AppearanceMode")
        if document["AppearanceMode"] != "Dual":
            raise ValueError("Appearance mode must be Dual")
    if isinstance(document, dict) and "WaterMode" in document:
        fields.add("WaterMode")
        if document["WaterMode"] != "Lakes":
            raise ValueError("Water mode must be Lakes")
    if isinstance(document, dict) and "ElevationSpacingMeters" in document:
        fields.add("ElevationSpacingMeters")
        if type(document["ElevationSpacingMeters"]) is not int or document["ElevationSpacingMeters"] not in (60, 120):
            raise ValueError("Elevation spacing must be 60 or 120 meters")
    if not isinstance(document, dict) or set(document) != fields:
        raise ValueError("Unexpected region request fields")
    for field in ("LatitudeE6", "LongitudeE6", "RadiusMeters"):
        if type(document[field]) is not int:
            raise ValueError("Region coordinates and radius must be integers")
    if document["RadiusMeters"] not in RADII:
        raise ValueError("Choose a radius of 2000, 5000, 10000, or 20000 meters")
    if document["ElevationProvider"] not in ("Auto", "USGS", "Copernicus"):
        raise ValueError("Unknown elevation provider")
    if abs(document["LatitudeE6"]) >= 75_000_000 or not -180_000_000 < document["LongitudeE6"] < 180_000_000:
        raise ValueError("Polar and antimeridian regions are not supported in this milestone")
    west, south, east, north = bounds(document)
    if west <= -180 or east >= 180 or south <= -75 or north >= 75:
        raise ValueError("The complete region and halo must stay inside the supported projection")
    return {field: value for field, value in document.items() if field != "ElevationSpacingMeters" or value != SPACING}


def pipeline(request):
    if request.get("AppearanceMode") == "Dual":
        return APPEARANCE_PIPELINE
    return WATER_PIPELINE if request.get("WaterMode") == "Lakes" else PIPELINE


def extent(request):
    return math.ceil(request["RadiusMeters"] / CHUNK) * CHUNK


def spacing(request):
    return request.get("ElevationSpacingMeters", SPACING)


def width(request):
    return (extent(request) + spacing(request)) * 2 // spacing(request) + 1


def bounds(request):
    latitude = request["LatitudeE6"] / 1e6
    longitude = request["LongitudeE6"] / 1e6
    delta_latitude = math.degrees((extent(request) + spacing(request) * 1.5) / EARTH_RADIUS)
    delta_longitude = delta_latitude / math.cos(math.radians(latitude))
    return longitude - delta_longitude, latitude - delta_latitude, longitude + delta_longitude, latitude + delta_latitude


def plan(radius):
    count = math.ceil(radius / CHUNK)
    return [(column, row) for row in range(-count, count) for column in range(-count, count)
            if max(column * CHUNK, min(0, (column + 1) * CHUNK)) ** 2
            + max(row * CHUNK, min(0, (row + 1) * CHUNK)) ** 2 <= radius ** 2]
