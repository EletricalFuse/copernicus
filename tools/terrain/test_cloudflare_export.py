import argparse
import hashlib
import io
import json
from pathlib import Path
import tempfile
import time
import unittest
from unittest.mock import patch
import urllib.error
import urllib.parse
import urllib.request
import urllib.response

import export_cloudflare
import test_tile_service
import tile_service


ENDPOINT_ORIGIN = None
VALIDATOR_USER_AGENT = "Copernicus-Elevation-Validator/0.1"


class CloudflareExportTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        fixture = test_tile_service.TileServiceTests()
        cls.regions = {radius: fixture.synthetic_region(radius) for radius in tile_service.STAGES}

    def export(self, output, check=False):
        with patch.object(tile_service.RegionStore, "prepare", side_effect=lambda radius: self.regions[radius]), \
                patch.object(tile_service.fetch_dem, "download") as download:
            inventory = export_cloudflare.export_bundle(output=output, check=check)
            download.assert_not_called()
            return inventory

    def test_all_routes_match_the_existing_tile_contract(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "bundle"
            inventory = self.export(output)
            self.assertEqual(inventory["ResponseCount"], 705)
            self.assertEqual([entry["TileCount"] for entry in inventory["Regions"]], [12, 32, 112, 384])
            self.assertEqual([entry["PackCount"] for entry in inventory["Regions"]], [4, 12, 32, 112])
            self.assertEqual(json.loads((output / "inventory.json").read_bytes()), inventory)
            for radius, region in self.regions.items():
                prefix = output / "assets" / "v1" / "rainier" / str(radius)
                self.assertEqual((prefix / "manifest.json").read_bytes(), tile_service.encode(region.manifest))
                for column, row in region.tiles:
                    path = prefix / region.manifest["Id"] / str(column) / f"{row}.json"
                    self.assertEqual(path.read_bytes(), tile_service.encode(region.tile(column, row)))
                members = set()
                for column, row in {(column // 2, row // 2) for column, row in region.tiles}:
                    path = prefix / region.manifest["Id"] / "packs" / "2" / str(column) / f"{row}.json"
                    self.assertEqual(path.read_bytes(), tile_service.encode(region.pack(column, row)))
                    pack = json.loads(path.read_bytes())
                    self.assertEqual((pack["Version"], pack["Size"], pack["Id"], pack["Column"], pack["Row"]),
                                     (1, 2, region.manifest["Id"], column, row))
                    self.assertGreaterEqual(len(pack["Tiles"]), 1)
                    self.assertLessEqual(len(pack["Tiles"]), 4)
                    self.assertLessEqual(path.stat().st_size, export_cloudflare.MAX_RESPONSE_BYTES)
                    for entry in pack["Tiles"]:
                        coordinates = (entry["Column"], entry["Row"])
                        self.assertNotIn(coordinates, members)
                        members.add(coordinates)
                        self.assertEqual((coordinates[0] // 2, coordinates[1] // 2), (column, row))
                        self.assertEqual(tile_service.encode(entry["Grid"]),
                                         tile_service.encode(region.tile(*coordinates)))
                self.assertEqual(members, region.tiles)
            self.assertEqual(json.loads((output / "assets" / "health").read_bytes()),
                             {"Service": "earth-elevation-v1", "Stages": list(tile_service.STAGES)})
            for path, entry in inventory["Files"].items():
                payload = (output / path).read_bytes()
                self.assertEqual(entry["Bytes"], len(payload))
                self.assertEqual(entry["Sha256"], hashlib.sha256(payload).hexdigest())
            self.assertFalse((output / "assets" / "inventory.json").exists())
            self.assertFalse(list((output / "assets").rglob("*.tif")))

    def test_repeat_export_and_check_do_not_rewrite_files(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "bundle"
            first = self.export(output)
            modified = (output / "inventory.json").stat().st_mtime_ns
            self.assertEqual(self.export(output), first)
            self.assertEqual(self.export(output, check=True), first)
            self.assertEqual((output / "inventory.json").stat().st_mtime_ns, modified)

    def test_unexpected_files_are_rejected_without_deleting_them(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "bundle"
            self.export(output)
            extra = output / "assets" / "private.txt"
            extra.write_text("do not publish", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "unexpected files"):
                self.export(output, check=True)
            self.assertEqual(extra.read_text(encoding="utf-8"), "do not publish")

    def test_tampered_and_missing_exports_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "bundle"
            with self.assertRaisesRegex(ValueError, "Export is missing"):
                self.export(output, check=True)
            self.assertFalse(output.exists())
            self.export(output)
            (output / "assets" / "health").write_bytes(b"{}")
            with self.assertRaisesRegex(ValueError, "differs from the validated cache"):
                self.export(output)
            self.assertEqual((output / "assets" / "health").read_bytes(), b"{}")

    def test_missing_cache_never_downloads_or_creates_an_export(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "bundle"
            with patch.object(tile_service.fetch_dem, "download") as download:
                with self.assertRaises(FileNotFoundError):
                    export_cloudflare.export_bundle(cache=Path(directory) / "cache", output=output)
                download.assert_not_called()
            self.assertFalse(output.exists())

    def test_payload_limits_are_enforced_before_writing(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "bundle"
            with patch.object(export_cloudflare, "MAX_RESPONSE_BYTES", 1):
                with self.assertRaisesRegex(ValueError, "payload budget"):
                    self.export(output)
            self.assertFalse(output.exists())

    def test_pack_payload_limit_is_checked_independently_of_single_tiles(self):
        documents = [region.manifest for region in self.regions.values()]
        documents.extend(region.tile(column, row)
                         for region in self.regions.values() for column, row in region.tiles)
        limit = max(len(tile_service.encode(document)) for document in documents)
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "bundle"
            with patch.object(export_cloudflare, "MAX_RESPONSE_BYTES", limit):
                with self.assertRaisesRegex(ValueError, "payload budget: .*/packs/2/"):
                    self.export(output)
            self.assertFalse(output.exists())

    def test_config_only_exposes_the_generated_assets(self):
        config = json.loads((export_cloudflare.CONFIG_DIRECTORY / "wrangler.json").read_text(encoding="utf-8"))
        assets = (export_cloudflare.CONFIG_DIRECTORY / config["assets"]["directory"]).resolve()
        self.assertEqual(assets, export_cloudflare.DEFAULT_OUTPUT / "assets")
        self.assertNotIn("main", config)
        self.assertFalse(config["preview_urls"])
        self.assertEqual(config["assets"]["not_found_handling"], "none")
        self.assertEqual(config["assets"]["html_handling"], "none")
        headers = (export_cloudflare.CONFIG_DIRECTORY / "headers.txt").read_text(encoding="utf-8")
        self.assertIn("/v1/rainier/:radius/manifest.json\n  Content-Type: application/json; charset=utf-8\n"
                      "  Cache-Control: public, max-age=0, must-revalidate", headers)
        self.assertIn("/v1/rainier/:radius/:dataset/*", headers)
        self.assertIn("Cache-Control: public, max-age=31536000, immutable", headers)
        package = json.loads((export_cloudflare.CONFIG_DIRECTORY / "package.json").read_text(encoding="utf-8"))
        self.assertFalse(package.get("dependencies"))
        self.assertEqual(set(package["devDependencies"]), {"wrangler"})
        lock = json.loads((export_cloudflare.CONFIG_DIRECTORY / "package-lock.json").read_text(encoding="utf-8"))
        self.assertFalse(any(path.startswith("..") or entry.get("link") for path, entry in lock["packages"].items()))


class CloudflareEndpointTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not ENDPOINT_ORIGIN:
            raise unittest.SkipTest("Pass --endpoint ORIGIN to check Wrangler or a deployed endpoint")
        if not (export_cloudflare.DEFAULT_OUTPUT / "inventory.json").is_file():
            raise RuntimeError("Run export_cloudflare.py before checking an endpoint")

    def request(self, path, method="GET", expected_status=200):
        time.sleep(0.25)
        request = urllib.request.Request(ENDPOINT_ORIGIN + path, method=method, headers={
            "User-Agent": VALIDATOR_USER_AGENT,
            "Accept": "application/json",
        })
        try:
            response = urllib.request.urlopen(request, timeout=15)
        except urllib.error.HTTPError as error:
            response = error
        with response:
            body = response.read(export_cloudflare.MAX_RESPONSE_BYTES + 1)
            self.assertLessEqual(len(body), export_cloudflare.MAX_RESPONSE_BYTES)
            self.assertEqual(response.geturl(), ENDPOINT_ORIGIN + path, "Unexpected redirect")
            diagnostic_headers = {
                name: response.headers.get(name)
                for name in ("Server", "Content-Type", "CF-Ray", "CF-Mitigated")
            }
            self.assertEqual(response.status, expected_status,
                             f"{method} {path}; headers={diagnostic_headers}; body={body[:256]!r}")
            return response.status, response.headers, body

    def assert_asset(self, path, cache_control):
        _, headers, body = self.request(path)
        self.assertEqual(headers.get_content_type(), "application/json")
        self.assertEqual(headers.get("Cache-Control"), cache_control)
        self.assertEqual(headers.get("X-Content-Type-Options"), "nosniff")
        self.assertEqual(body, (export_cloudflare.DEFAULT_OUTPUT / "assets" / path.lstrip("/")).read_bytes())
        return json.loads(body)

    def test_health_manifests_sample_tiles_and_packs_match_the_export(self):
        self.assert_asset("/health", "no-store")
        for radius in tile_service.STAGES:
            prefix = f"/v1/rainier/{radius}"
            manifest = self.assert_asset(f"{prefix}/manifest.json", "public, max-age=0, must-revalidate")
            for column in (-1, 0):
                self.assert_asset(f"{prefix}/{manifest['Id']}/{column}/0.json",
                                  "public, max-age=31536000, immutable")
                self.assert_asset(f"{prefix}/{manifest['Id']}/packs/2/{column}/0.json",
                                  "public, max-age=31536000, immutable")

    def test_unknown_and_private_paths_return_404_not_a_fallback_page(self):
        for path in ("/", "/inventory.json", "/source.tif", "/_headers", "/.env",
                     "/v1/rainier/3000/manifest.json", f"/v1/rainier/2000/{'0' * 64}/0/0.json",
                     f"/v1/rainier/2000/{'0' * 64}/packs/2/0/0.json"):
            with self.subTest(path=path):
                self.request(path, expected_status=404)

    def test_head_is_read_only_and_post_is_rejected(self):
        _, headers, body = self.request("/health", "HEAD")
        self.assertEqual(headers.get_content_type(), "application/json")
        self.assertEqual(body, b"")
        self.request("/health", "POST", expected_status=405)


class CloudflareClientTests(unittest.TestCase):
    def test_requests_identify_the_validator_for_every_method(self):
        origin = "https://terrain.example"
        client = CloudflareEndpointTests()
        for method, status in (("GET", 200), ("HEAD", 200), ("POST", 405)):
            with self.subTest(method=method):
                response = urllib.response.addinfourl(io.BytesIO(b""), {}, origin + "/health", status)
                with patch.dict(globals(), ENDPOINT_ORIGIN=origin), patch.object(time, "sleep"), \
                        patch.object(urllib.request, "urlopen", return_value=response) as open_request:
                    self.assertEqual(client.request("/health", method, status)[0], status)
                request = open_request.call_args.args[0]
                headers = {name.lower(): value for name, value in request.header_items()}
                self.assertEqual(request.get_method(), method)
                self.assertEqual(headers["user-agent"], VALIDATOR_USER_AGENT)
                self.assertEqual(headers["accept"], "application/json")
                self.assertEqual(open_request.call_args.kwargs["timeout"], 15)

    def test_cloudflare_denials_remain_failures_with_bounded_diagnostics(self):
        origin = "https://terrain.example"
        body = b"error code: 1010\n" + b"x" * 300 + b"not-in-excerpt"
        headers = {"Server": "cloudflare", "CF-Ray": "test-ray", "Set-Cookie": "private-cookie"}
        response = urllib.error.HTTPError(origin + "/health", 403, "Forbidden", headers, io.BytesIO(body))
        with patch.dict(globals(), ENDPOINT_ORIGIN=origin), patch.object(time, "sleep"), \
                patch.object(urllib.request, "urlopen", side_effect=response):
            with self.assertRaises(AssertionError) as failure:
                CloudflareEndpointTests().request("/health")
        message = str(failure.exception)
        self.assertIn("403 != 200", message)
        self.assertIn("error code: 1010", message)
        self.assertIn("test-ray", message)
        self.assertNotIn("not-in-excerpt", message)
        self.assertNotIn("private-cookie", message)

    def test_expected_missing_assets_still_require_404(self):
        origin = "https://terrain.example"
        for status in (404, 403):
            with self.subTest(status=status):
                response = urllib.error.HTTPError(origin + "/missing", status, "Error", {}, io.BytesIO(b"error"))
                with patch.dict(globals(), ENDPOINT_ORIGIN=origin), patch.object(time, "sleep"), \
                        patch.object(urllib.request, "urlopen", side_effect=response):
                    client = CloudflareEndpointTests()
                    if status == 404:
                        self.assertEqual(client.request("/missing", expected_status=404)[0], 404)
                    else:
                        with self.assertRaises(AssertionError):
                            client.request("/missing", expected_status=404)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--endpoint")
    arguments, remaining = parser.parse_known_args()
    if arguments.endpoint:
        origin = urllib.parse.urlsplit(arguments.endpoint)
        if (origin.scheme not in ("http", "https") or not origin.hostname
                or (origin.scheme == "http" and origin.hostname != "127.0.0.1")
                or origin.username or origin.password or origin.path not in ("", "/")
                or origin.query or origin.fragment):
            parser.error("Use an HTTPS origin or http://127.0.0.1:PORT for local preview")
        ENDPOINT_ORIGIN = arguments.endpoint.rstrip("/")
    unittest.main(argv=[__file__, *remaining])
