from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
import sys
import threading

import contract


LOCK = threading.Lock()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.respond(200 if self.path == "/health" else 404,
                     {"Service": contract.PIPELINE, "ContractVersion": 2, "FullFeatureRadii": list(contract.RADII)})

    def do_POST(self):
        if self.headers.get("Origin") or self.headers.get_content_type() != "application/json":
            self.respond(403, {"Error": "Only backend JSON requests are accepted"})
            return
        if self.path != "/prepare":
            self.respond(404, {"Error": "Unknown processor route"})
            return
        self.connection.settimeout(10)
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 1024 or self.headers.get("Transfer-Encoding"):
                raise ValueError("Invalid request size")
            request = contract.validate(json.loads(self.rfile.read(size)))
        except (ValueError, TypeError, TimeoutError) as error:
            self.respond(400, {"Error": "Invalid region request: " + str(error)[:160]})
            return
        if not LOCK.acquire(blocking=False):
            self.respond(503, {"Error": "Processor busy"})
            return
        try:
            result = subprocess.run([sys.executable, str(Path(__file__).with_name("prepare.py"))],
                                    input=contract.encode(request), capture_output=True, timeout=480, check=False)
            if result.returncode != 0 or len(result.stdout) > 16 * 1024 * 1024:
                diagnostic = result.stderr.decode(errors="replace")[-2000:]
                print(diagnostic, flush=True)
                lines = [line.strip() for line in diagnostic.splitlines() if line.strip()]
                detail = " ".join(lines[-1].split()) if lines else "Processor returned no diagnostic"
                if len(result.stdout) > 16 * 1024 * 1024:
                    detail = "Prepared bundle exceeds the 16 MiB budget"
                self.respond(422 if result.returncode == 2 else 500,
                             {"Error": "Elevation processor failed: " + detail[:200]})
            else:
                self.respond(200, json.loads(result.stdout))
        except subprocess.TimeoutExpired:
            self.respond(422, {"Error": "Preparation exceeded the eight-minute processor deadline"})
        finally:
            LOCK.release()

    def respond(self, status, document):
        payload = contract.encode(document)
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        try:
            self.wfile.write(payload)
        except (BrokenPipeError, ConnectionResetError):
            pass


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
