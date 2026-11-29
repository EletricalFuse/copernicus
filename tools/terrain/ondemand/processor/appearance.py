import datetime
import math
import time

import numpy
import rasterio
from rasterio.enums import Resampling
from rasterio.transform import from_bounds
from rasterio.warp import reproject

import contract
from providers import ProviderError


CLASSES = (0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 95, 100)
LAND_COVER = "ESA WorldCover 2021 v200"
IMAGERY = "ESA WorldCover Sentinel-2 2021 RGBNIR v200"
ATTRIBUTION = ("\u00a9 ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) "
               "processed by ESA WorldCover consortium; resampled and color-adjusted; CC-BY 4.0; "
               "https://esa-worldcover.org/en/data-access; https://creativecommons.org/licenses/by/4.0/")
COLOR_TRANSFORM = "RGB bands 1/2/3; reflectance / 0.35, clipped, gamma 2.2, RGB8"


def sources(request, imagery):
    west, south, east, north = contract.bounds(request)
    step = 1 if imagery else 3
    urls = []
    for latitude in range(math.floor(south / step) * step, math.floor(north / step) * step + 1, step):
        for longitude in range(math.floor(west / step) * step, math.floor(east / step) * step + 1, step):
            northing = f"{'N' if latitude >= 0 else 'S'}{abs(latitude):02d}"
            easting = f"{'E' if longitude >= 0 else 'W'}{abs(longitude):03d}"
            name = f"ESA_WorldCover_10m_2021_v200_{northing}{easting}"
            if imagery:
                urls.append("https://esa-worldcover-s2.s3.eu-central-1.amazonaws.com/"
                            f"rgbnir/2021/{northing}/{name}_S2RGBNIR.tif")
            else:
                urls.append(f"https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/{name}_Map.tif")
    if len(urls) > 4:
        raise ProviderError("Appearance region exceeds the source-tile budget")
    return urls


def read_channel(request, imagery):
    width = contract.width(request)
    urls = sources(request, imagery)
    bands = (1, 2, 3) if imagery else (1,)
    output = numpy.full((len(bands), width, width), numpy.nan if imagery else 0,
                        dtype=numpy.float32 if imagery else numpy.uint8)
    transform = from_bounds(*contract.bounds(request), width, width)
    with rasterio.Env(GDAL_DISABLE_READDIR_ON_OPEN="EMPTY_DIR", GDAL_HTTP_TIMEOUT="30",
                      GDAL_HTTP_CONNECTTIMEOUT="10", GDAL_HTTP_MAX_RETRY="1", GDAL_HTTP_RETRY_DELAY="1",
                      GDAL_CACHEMAX=32 * 1024 * 1024, CPL_VSIL_CURL_ALLOWED_EXTENSIONS=".tif"):
        for url in urls:
            with rasterio.open(url) as source:
                if source.crs != rasterio.crs.CRS.from_epsg(4326) or source.count != (4 if imagery else 1):
                    raise ProviderError("Unexpected appearance source CRS or band count")
                if imagery and source.tags().get("bands") != (
                        "Band 1: B04 (Red), Band 2: B03 (Green), Band 3: B02 (Blue), Band 4: B08 (Infrared)"):
                    raise ProviderError("Unexpected imagery band order")
                for index, band in enumerate(bands):
                    reproject(source=rasterio.band(source, band), destination=output[index],
                              dst_transform=transform, dst_crs="EPSG:4326", src_nodata=0,
                              dst_nodata=numpy.nan if imagery else 0,
                              resampling=Resampling.average if imagery else Resampling.mode,
                              init_dest_nodata=False, num_threads=1, warp_mem_limit=32)
    return output if imagery else output[0]


def rgb8(reflectance):
    valid = numpy.isfinite(reflectance).all(axis=0) & (reflectance > 0).all(axis=0) & (reflectance <= 10000).all(axis=0)
    safe = numpy.where(valid[None, :, :], reflectance, 0)
    channels = numpy.rint(numpy.clip(safe / 3500, 0, 1) ** (1 / 2.2) * 255).astype(numpy.int32)
    return numpy.where(valid, channels[0] * 65536 + channels[1] * 256 + channels[2], -1)


def prepare(request, reader=read_channel):
    started = time.monotonic()
    try:
        classes = numpy.asarray(reader(request, False))
        reflectance = numpy.asarray(reader(request, True))
    except (rasterio.errors.RasterioError, OSError, ValueError) as error:
        raise ProviderError(f"Appearance source unavailable ({type(error).__name__}); no degraded snapshot cached") from error
    width = contract.width(request)
    if classes.shape != (width, width) or reflectance.shape != (3, width, width):
        raise ProviderError("Appearance source dimensions disagree with the DEM snapshot")
    if not numpy.isin(classes, CLASSES).all():
        raise ProviderError("Unknown WorldCover class")
    classes = classes.astype(numpy.uint8)
    colors = rgb8(reflectance)
    class_count = int(numpy.count_nonzero(classes))
    rgb_count = int(numpy.count_nonzero(colors >= 0))
    if not class_count or not rgb_count:
        raise ProviderError("Appearance source has no valid regional samples; choose Legacy to generate without it")
    metadata = {
        "Version": 1, "Mode": "Dual", "LandCover": LAND_COVER, "Imagery": IMAGERY,
        "Attribution": ATTRIBUTION, "ColorTransform": COLOR_TRANSFORM,
        "Sampling": "Land cover: area mode; imagery: area average; both on the DEM grid and halo",
        "MissingPolicy": "Class 0: elevation/slope fallback; RGB -1: material palette; lake masks stay blue",
        "ClassSha256": contract.digest(classes.tolist()), "RgbSha256": contract.digest(colors.tolist()),
        "SampleCount": width * width, "LandCoverValidSamples": class_count, "ImageryValidSamples": rgb_count,
        "Sources": sources(request, False) + sources(request, True),
        "RetrievedUtc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "PreparationMilliseconds": round((time.monotonic() - started) * 1000, 2),
    }
    return classes, colors, metadata
