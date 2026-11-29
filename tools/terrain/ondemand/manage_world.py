"""Stage an existing snapshot or compare-and-swap its compatible world head."""
import argparse
import getpass
import json
import os
import re
import urllib.error
import urllib.parse
import urllib.request

from check_endpoint import http_error_detail


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--endpoint", required=True)
    actions = parser.add_subparsers(dest="action", required=True)
    stage = actions.add_parser("stage", help="Adapt an existing Ready dataset; never fetch upstream sources")
    stage.add_argument("--dataset", required=True)
    status = actions.add_parser("status")
    status.add_argument("--region", required=True)
    promote = actions.add_parser("promote", help="Promote or roll back with the separate WORLD_ADMIN_KEY")
    promote.add_argument("--region", required=True)
    promote.add_argument("--revision", required=True)
    promote.add_argument("--expected", required=True, help="Current revision ID, or none for an empty head")
    args = parser.parse_args()
    endpoint = args.endpoint.rstrip("/")
    parsed = urllib.parse.urlsplit(endpoint)
    if parsed.scheme != "https" or not parsed.hostname or parsed.path or parsed.query or parsed.fragment or parsed.username or parsed.password:
        parser.error("Use an HTTPS origin")
    for name in ("dataset", "region", "revision", "expected"):
        value = getattr(args, name, None)
        if value is not None and not (name == "expected" and value == "none") and not re.fullmatch(r"[a-f0-9]{64}", value):
            parser.error(f"Invalid {name} ID")
    variable = "WORLD_ADMIN_KEY" if args.action == "promote" else "TERRAIN_API_KEY"
    key = os.environ.get(variable) or getpass.getpass(f"{variable} (hidden): ")
    if not 32 <= len(key) <= 480 or any(not 33 <= ord(char) <= 126 for char in key):
        parser.error("Use the raw printable ASCII key without whitespace or control characters")
    if args.action == "stage":
        path, body = "/v3/worlds", {"DatasetId": args.dataset, "ReaderVersion": 1}
    else:
        path = f"/v3/heads/{args.region}/reader-1/surface-foliage-v1"
        body = {"Revision": args.revision, "ExpectedRevision": None if args.expected == "none" else args.expected} if args.action == "promote" else None
    request = urllib.request.Request(endpoint + path, data=json.dumps(body).encode() if body is not None else None,
                                     headers={"Authorization": "Bearer " + key, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            result = json.loads(response.read(1048576))
    except urllib.error.HTTPError as error:
        parser.exit(1, f"World HTTP {error.code}: {http_error_detail(error, key)}\n")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
