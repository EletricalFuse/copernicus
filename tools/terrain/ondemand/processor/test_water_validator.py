import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import unittest
import tempfile
from unittest.mock import patch

import contract
import prepare
from test_processor import synthetic
from test_water import REQUEST, SQUARE, payload, way


SPEC = importlib.util.spec_from_file_location("check_endpoint", Path(__file__).resolve().parents[1] / "check_endpoint.py")
VALIDATOR = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(VALIDATOR)


class ValidatorTests(unittest.TestCase):
    def test_malformed_production_key_is_rejected_before_network_access(self):
        for key in ("private-test-key\x01", "private-test-key\n", " private-test-key", "private-test-key\u200b", "x" * 481):
            with self.subTest(key_length=len(key)):
                output = io.StringIO()
                with patch("sys.argv", ["check_endpoint.py", "--endpoint", "https://terrain.test"]), \
                        patch.dict(os.environ, {"TERRAIN_API_KEY": key}), \
                        patch.object(VALIDATOR.urllib.request, "urlopen") as network, contextlib.redirect_stderr(output):
                    with self.assertRaises(SystemExit) as caught:
                        VALIDATOR.main()
                self.assertEqual(caught.exception.code, 2)
                network.assert_not_called()
                self.assertIn("without spaces or control characters", output.getvalue())
                self.assertNotIn("private-test-key", output.getvalue())

    def test_local_key_reader_handles_generated_files_without_exposing_invalid_values(self):
        key = "test-only-" + "a" * 32 + "=="
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / ".dev.vars"
            for value in (key, '"' + key + '"', "'" + key + "'"):
                path.write_text("# Local test\nTERRAIN_API_KEY=" + value + "\n", encoding="utf-8-sig")
                self.assertEqual(VALIDATOR.read_local_key(path), key)
            for text in ("", "OTHER=" + key, "TERRAIN_API_KEY=short",
                         "TERRAIN_API_KEY=" + key + "\nTERRAIN_API_KEY=" + key,
                         "TERRAIN_API_KEY=" + key + " has spaces"):
                path.write_text(text, encoding="utf-8")
                with self.assertRaises(ValueError) as caught:
                    VALIDATOR.read_local_key(path)
                self.assertNotIn(key, str(caught.exception))
            with self.assertRaises(ValueError):
                VALIDATOR.read_local_key(Path(directory) / "missing")

    def test_local_lake_preset_reads_local_file_ignores_environment_and_never_prompts(self):
        request = {**REQUEST, "LatitudeE6": 46498000, "LongitudeE6": 7727000}
        bundle = prepare.prepare(request, {"Copernicus": lambda region: synthetic(region, "Copernicus")}, payload())
        manifest = bundle["Manifest"]
        key = "test-only-" + "b" * 32
        requests = []

        def response(message, timeout):
            requests.append(message)
            self.assertTrue(message.full_url.startswith("http://127.0.0.1:8793/"))
            self.assertEqual(message.get_header("Authorization"), "Bearer " + key)
            if message.data:
                self.assertEqual(json.loads(message.data), request)
                document = {"Id": "a" * 64, "State": "Ready", "Request": request, "ManifestId": manifest["Id"]}
            elif message.full_url.endswith("manifest.json"):
                document = manifest
            else:
                document = bundle["Packs"]["packs/" + message.full_url.split("/packs/")[1]]
            return io.BytesIO(contract.encode(document))

        output = io.StringIO()
        with patch("sys.argv", ["check_endpoint.py", "--local-lake"]), \
                patch.dict(os.environ, {"TERRAIN_API_KEY": "stale-shell-value"}), \
                patch.object(VALIDATOR, "read_local_key", return_value=key) as reader, \
                patch.object(VALIDATOR.getpass, "getpass") as prompt, \
                patch.object(VALIDATOR.urllib.request, "urlopen", side_effect=response), contextlib.redirect_stdout(output):
            VALIDATOR.main()
            self.assertEqual(os.environ["TERRAIN_API_KEY"], "stale-shell-value")
        reader.assert_called_once_with()
        prompt.assert_not_called()
        self.assertEqual(len(requests), 7)
        self.assertIn("PASS 12 tiles / 4 packs; source Copernicus", output.getvalue())
        self.assertNotIn(key, output.getvalue())

    def test_local_mode_rejects_remote_endpoint_and_missing_key_before_network_or_prompt(self):
        for arguments in (["--local-lake", "--endpoint", "https://example.com"], ["--local-lake"]):
            with patch("sys.argv", ["check_endpoint.py", *arguments]), \
                    patch.object(VALIDATOR, "read_local_key", side_effect=ValueError("Local key unavailable")), \
                    patch.object(VALIDATOR.urllib.request, "urlopen") as network, \
                    patch.object(VALIDATOR.getpass, "getpass") as prompt, contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit) as caught:
                    VALIDATOR.main()
                self.assertEqual(caught.exception.code, 2)
                network.assert_not_called()
                prompt.assert_not_called()

    def test_local_401_reports_reload_instruction_without_printing_key(self):
        output = io.StringIO()
        key = "test-only-" + "c" * 32
        failure = VALIDATOR.urllib.error.HTTPError("http://127.0.0.1:8793/v2/regions", 401, "Unauthorized", {}, None)
        with patch("sys.argv", ["check_endpoint.py", "--local-lake"]), \
                patch.object(VALIDATOR, "read_local_key", return_value=key), \
                patch.object(VALIDATOR.urllib.request, "urlopen", side_effect=failure), contextlib.redirect_stderr(output):
            with self.assertRaises(SystemExit) as caught:
                VALIDATOR.main()
        self.assertEqual(caught.exception.code, 1)
        self.assertIn("Restart npm run dev", output.getvalue())
        self.assertNotIn(key, output.getvalue())

    def test_cli_checks_water_packs_and_reuses_snapshot_without_echoing_secret(self):
        bundle = prepare.prepare(REQUEST, {"USGS": synthetic}, payload(way(1, SQUARE)))
        manifest = bundle["Manifest"]
        requests = []

        def response(message, timeout):
            requests.append(message)
            if message.data:
                self.assertEqual(json.loads(message.data), REQUEST)
                document = {"Id": "a" * 64, "State": "Ready", "Request": REQUEST, "ManifestId": manifest["Id"]}
            elif message.full_url.endswith("manifest.json"):
                document = manifest
            else:
                document = bundle["Packs"]["packs/" + message.full_url.split("/packs/")[1]]
            return io.BytesIO(contract.encode(document))

        arguments = ["check_endpoint.py", "--endpoint", "http://127.0.0.1:8793", "--water", "Lakes"]
        output = io.StringIO()
        with patch("sys.argv", arguments), patch.dict(os.environ, {"TERRAIN_API_KEY": "unit-test-only-key"}), \
                patch.object(VALIDATOR.urllib.request, "urlopen", side_effect=response), contextlib.redirect_stdout(output):
            VALIDATOR.main()
        self.assertEqual(len(requests), 7)
        self.assertIn("PASS 12 tiles / 4 packs", output.getvalue())
        self.assertIn("Water: 1 lake bodies / 2 source triangles", output.getvalue())
        self.assertNotIn("unit-test-only-key", output.getvalue())

    def test_http_error_details_are_bounded_and_redacted(self):
        key = "test-only-private-key-" * 8
        cases = (
            (json.dumps({"Error": f"Problem {key}\n\t\u0000" + "details " * 50}).encode(), "Problem [redacted] details"),
            (b"x" * 4097, "Error response exceeds the diagnostic size limit"),
            (b"<html>gateway error</html>", "Error response is missing, unreadable or not JSON"),
            (b"{}", "Unrecognized JSON error response"),
            (b"[]", "Unrecognized JSON error response"),
        )
        for payload_value, expected in cases:
            with self.subTest(expected=expected):
                body = io.BytesIO(payload_value)
                error = VALIDATOR.urllib.error.HTTPError("https://terrain.test/v2/regions", 400, "Bad Request", {}, body)
                detail = VALIDATOR.http_error_detail(error, key)
                self.assertTrue(detail.startswith(expected))
                self.assertLessEqual(len(detail), 200)
                self.assertNotIn("test-only-private-key", detail)
                self.assertFalse(any(not character.isprintable() for character in detail))
                self.assertTrue(body.closed)

    def test_retry_400_identifies_the_route_and_preserves_the_server_error(self):
        key = "test-only-production-key-" + "d" * 32
        request = {**REQUEST, "LatitudeE6": 46498000, "LongitudeE6": 7727000, "ElevationProvider": "Auto"}
        job_id = "a" * 64
        messages = []

        def response(message, timeout):
            messages.append(message)
            if len(messages) == 1:
                self.assertEqual(json.loads(message.data), request)
                return io.BytesIO(contract.encode({"Id": job_id, "State": "Failed", "Request": request}))
            self.assertEqual(message.full_url, f"https://terrain.test/v2/jobs/{job_id}/retry")
            self.assertEqual(message.get_method(), "POST")
            self.assertEqual(message.data, b"{}")
            raise VALIDATOR.urllib.error.HTTPError(message.full_url, 400, "Bad Request", {},
                                                  io.BytesIO(contract.encode({"Error": "Retry body must be an empty object"})))

        arguments = ["check_endpoint.py", "--endpoint", "https://terrain.test", "--latitude", "46.498",
                     "--longitude", "7.727", "--water", "Lakes", "--retry-failed"]
        output = io.StringIO()
        with patch("sys.argv", arguments), patch.dict(os.environ, {"TERRAIN_API_KEY": key}), \
                patch.object(VALIDATOR.urllib.request, "urlopen", side_effect=response), contextlib.redirect_stderr(output):
            with self.assertRaises(SystemExit) as caught:
                VALIDATOR.main()
        self.assertEqual(caught.exception.code, 1)
        self.assertEqual(len(messages), 2)
        self.assertIn(f"Terrain HTTP 400 (POST /v2/jobs/{job_id}/retry): Retry body must be an empty object", output.getvalue())
        self.assertNotIn(key, output.getvalue())


if __name__ == "__main__":
    unittest.main()
