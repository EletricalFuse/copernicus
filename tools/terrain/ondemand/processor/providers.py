import datetime
import hashlib
import json
import math
import time
import urllib.error
import urllib.parse
import urllib.request
from contextlib import ExitStack

import numpy
import rasterio
from rasterio.io import MemoryFile
from rasterio.enums import Resampling
from rasterio.transform import from_bounds
from rasterio.warp import reproject

import contract


USGS_HOST = "elevation.nationalmap.gov"
USGS_SERVICE = f"https://{USGS_HOST}/arcgis/rest/services/3DEPElevation/ImageServer"
COPERNICUS_HOST = "copernicus-dem-30m.s3.amazonaws.com"
COPERNICUS_ATTRIBUTION = (
    "produced using Copernicus WorldDEM-30 © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH "
    "2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved"
)


class ProviderError(Exception):
    pass


class SafeRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, file_pointer, code, message, headers, new_url):
        check_url(new_url)
        return super().redirect_request(request, file_pointer, code, message, headers, new_url)


def check_url(url):
    parsed = urllib.parse.urlsplit(url)
    if (parsed.scheme != "https" or parsed.hostname not in (USGS_HOST, COPERNICUS_HOST)
            or parsed.port not in (None, 443) or parsed.username or parsed.password):
        raise ProviderError("Unexpected source download origin")


def download(url, limit):
    check_url(url)
    request = urllib.request.Request(url, headers={"User-Agent": "Copernicus-Terrain-Processor/0.1"})
    with urllib.request.build_opener(SafeRedirect()).open(request, timeout=45) as response:
        payload = response.read(limit + 1)
    if len(payload) > limit:
        raise ProviderError("Source response exceeds the download budget")
    return payload


def checked_samples(samples, request):
    expected = contract.width(request)
    values = numpy.ma.asarray(samples)
    if values.shape != (expected, expected) or numpy.ma.getmaskarray(values).any():
        raise ProviderError("Source does not cover the full region and sampling halo")
    values = numpy.asarray(values, dtype=numpy.float64)
    if not numpy.isfinite(values).all() or (values <= -500).any() or (values >= 9000).any():
        raise ProviderError("Source contains missing or invalid elevation; missing land is not ocean")
    return numpy.round(values, 2)


def usgs_candidate(request):
    west, south, east, north = contract.bounds(request)
    areas = ((-125, 24, -66, 50), (-170, 51, -130, 72), (-161, 18, -154, 23), (-68, 17, -64, 19))
    return any(west >= left and south >= bottom and east <= right and north <= top
               for left, bottom, right, top in areas)


def usgs(request):
    if not usgs_candidate(request):
        raise ProviderError("Outside the initial USGS candidate areas; use Auto or Copernicus")
    bounds = contract.bounds(request)
    width = contract.width(request)
    parameters = {
        "f": "json", "bbox": ",".join(map(str, bounds)), "bboxSR": "4326", "imageSR": "4326",
        "size": f"{width},{width}", "format": "tiff", "pixelType": "F32", "compression": "None",
        "interpolation": "RSP_BilinearInterpolation", "renderingRule": '{"rasterFunction":"None"}',
        "adjustAspectRatio": "false",
    }
    url = USGS_SERVICE + "/exportImage?" + urllib.parse.urlencode(parameters)
    exported = json.loads(download(url, 65536))
    if exported.get("error") or exported.get("width") != width or exported.get("height") != width:
        raise ProviderError("USGS export failed or changed the requested dimensions")
    for name, expected in zip(("xmin", "ymin", "xmax", "ymax"), bounds):
        if abs(exported["extent"][name] - expected) > 1e-9:
            raise ProviderError("USGS changed the requested geographic extent")
    raster_url = exported["href"].replace("http://", "https://", 1)
    if urllib.parse.urlsplit(raster_url).hostname != USGS_HOST:
        raise ProviderError("USGS returned an unexpected raster host")
    payload = download(raster_url, 4 * 1024 * 1024)
    with MemoryFile(payload) as memory, memory.open() as dataset:
        if dataset.count != 1 or dataset.crs != rasterio.crs.CRS.from_epsg(4326):
            raise ProviderError("Unexpected USGS raster coordinate system or band count")
        if any(abs(actual - expected) > 1e-8 for actual, expected in zip(dataset.bounds, bounds)):
            raise ProviderError("USGS raster and export extents disagree")
        samples = checked_samples(dataset.read(1, masked=True), request)
    return samples, {
        "Provider": "USGS", "Source": USGS_SERVICE, "SourceSha256": hashlib.sha256(payload).hexdigest(),
        "SourceHashKind": "Downloaded TIFF bytes",
        "Attribution": "USGS 3DEP elevation; colors are illustrative, not measured land cover",
        "VerticalDatum": "USGS source-native; not normalized", "SurfaceModel": "BareEarth",
        "Sources": [url],
    }


def copernicus_urls(request):
    west, south, east, north = contract.bounds(request)
    urls = []
    for latitude in range(math.floor(south), math.floor(north) + 1):
        for longitude in range(math.floor(west), math.floor(east) + 1):
            northing = f"{'N' if latitude >= 0 else 'S'}{abs(latitude):02d}_00"
            easting = f"{'E' if longitude >= 0 else 'W'}{abs(longitude):03d}_00"
            name = f"Copernicus_DSM_COG_10_{northing}_{easting}_DEM"
            urls.append(f"https://{COPERNICUS_HOST}/{name}/{name}.tif")
    if len(urls) > 8:
        raise ProviderError("Region exceeds the source-tile budget")
    return urls


def copernicus(request):
    urls = copernicus_urls(request)
    bounds = contract.bounds(request)
    width = contract.width(request)
    transform = from_bounds(*bounds, width, width)
    samples = numpy.full((width, width), numpy.nan, dtype=numpy.float64)
    with rasterio.Env(GDAL_DISABLE_READDIR_ON_OPEN="EMPTY_DIR", GDAL_HTTP_TIMEOUT="30",
                      GDAL_HTTP_CONNECTTIMEOUT="10", GDAL_HTTP_MAX_RETRY="1",
                      GDAL_HTTP_RETRY_DELAY="1", GDAL_CACHEMAX=32 * 1024 * 1024,
                      CPL_VSIL_CURL_ALLOWED_EXTENSIONS=".tif"), ExitStack() as stack:
        sources = [stack.enter_context(rasterio.open(url)) for url in urls]
        if any(source.count != 1 or source.crs != rasterio.crs.CRS.from_epsg(4326) for source in sources):
            raise ProviderError("Unexpected Copernicus coordinate system or band count")
        for source in sources:
            reproject(source=rasterio.band(source, 1), destination=samples,
                      dst_transform=transform, dst_crs="EPSG:4326", dst_nodata=numpy.nan,
                      resampling=Resampling.bilinear, init_dest_nodata=False, num_threads=1,
                      warp_mem_limit=32)
        samples = checked_samples(samples, request)
    return samples, {
        "Provider": "Copernicus", "Source": f"https://{COPERNICUS_HOST}/readme.html",
        "SourceSha256": hashlib.sha256(samples.astype("<f8").tobytes()).hexdigest(),
        "SourceHashKind": "Resampled regional float64 grid, not a hash of full upstream COG files",
        "Attribution": COPERNICUS_ATTRIBUTION, "VerticalDatum": "EGM2008", "SurfaceModel": "Surface",
        "Sources": urls,
    }


def select(request, adapters=None, pause=time.sleep):
    adapters = adapters or {"USGS": usgs, "Copernicus": copernicus}
    preferred = request["ElevationProvider"]
    candidates = (["USGS", "Copernicus"] if usgs_candidate(request) else ["Copernicus"]) if preferred == "Auto" else [preferred]
    failures = []
    for provider in candidates:
        for attempt in range(2):
            try:
                samples, metadata = adapters[provider](request)
                samples = checked_samples(samples, request)
                if metadata["Provider"] != provider:
                    raise ProviderError("Elevation adapter identity mismatch")
                return samples, {
                    **metadata, "FallbackReason": "; ".join(failures),
                    "RetrievedUtc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                    "VerticalNormalization": "None; one source per snapshot; water-height integration not enabled",
                }
            except (ProviderError, urllib.error.URLError, TimeoutError, rasterio.errors.RasterioError,
                    ValueError, KeyError, OSError) as error:
                if attempt == 0:
                    pause(1)
                else:
                    failures.append(f"{provider}: {type(error).__name__}")
    raise ProviderError("No complete elevation source available (" + "; ".join(failures) + ")")
