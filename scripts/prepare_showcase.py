"""Copy the paused-project showcase to a fresh folder; never stage or publish it."""

from __future__ import annotations

import argparse
import fnmatch
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sys
from urllib.parse import unquote


SOURCE = Path(__file__).resolve().parents[1]
MANIFEST = "SHOWCASE_MANIFEST.json"
ROOT_FILES = (
    "README.md", "LICENSE", ".gitignore", ".gitattributes",
    ".eslintrc.json", "package.json", "package-lock.json", "tsconfig.json",
    "jest.config.js", "earth.project.json", "aftman.toml",
    "scripts/prepare_showcase.py",
)
ROOT_DIRS = (
    "docs", "ReplicatedStorage", "ServerScriptService", "ServerStorage",
    "StarterPlayer", "StarterPlayerScripts", "resources", "tools/terrain",
    "tests", "benchmark-results", "src", "studio-plugin", "images", "prototypePlace",
)
SKIP_DIRS = {
    "node_modules", "dist", "build", "coverage", "tmp", "temp", "logs",
    "__pycache__", "venv", "pids", "cache",
}
SKIP_FILES = (
    ".env*", ".dev.vars*", "*.pem", "*.key", "*.pfx", "*.p12",
    "*.pyc", "*.pyo", "*.tsbuildinfo", "*.log", "*.pid", "*.pid.lock",
    "*.swp", "*.swo", "*.sqlite*", "*.db", "Thumbs.db", ".DS_Store",
    "latest-codex-transcript.txt",
)
TEXT_EXTENSIONS = {
    ".md", ".luau", ".lua", ".ts", ".js", ".mjs", ".json", ".jsonc",
    ".py", ".ps1", ".toml", ".txt", ".rbxmx", ".obj", ".mtl", ".svg",
}
TEXT_FILENAMES = {"LICENSE", "Dockerfile", ".gitignore", ".dockerignore", ".gitattributes"}
SECRET_PATTERNS = (
    re.compile(rb"github_pat_[A-Za-z0-9_]{20,}"),
    re.compile(rb"gh[pousr]_[A-Za-z0-9]{30,}"),
    re.compile(rb"AKIA[0-9A-Z]{16}"),
    re.compile(rb"-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----"),
    re.compile(rb"Bearer [A-Za-z0-9_.-]{24,}"),
)


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def selected_files() -> dict[str, Path]:
    selected: dict[str, Path] = {}
    for name in ROOT_FILES:
        path = SOURCE / name
        require(path.is_file(), f"Required showcase file is missing: {name}")
        selected[name] = path
    for name in ROOT_DIRS:
        base = SOURCE / name
        require(base.is_dir(), f"Required showcase folder is missing: {name}")
        for folder, dirs, files in os.walk(base, followlinks=False):
            dirs[:] = sorted(d for d in dirs if not d.startswith(".") and d not in SKIP_DIRS)
            for directory in dirs:
                require(not (Path(folder) / directory).is_symlink(), "Symlink directories are not exported")
            for filename in sorted(files):
                if any(fnmatch.fnmatch(filename, pattern) for pattern in SKIP_FILES):
                    continue
                if filename.startswith(".") and filename not in {".gitignore", ".dockerignore"}:
                    continue
                path = Path(folder) / filename
                selected[path.relative_to(SOURCE).as_posix()] = path
    for name, path in selected.items():
        require(not path.is_symlink(), f"Symlink files are not exported: {name}")
        require(path.resolve().is_relative_to(SOURCE), f"File escapes the source folder: {name}")
    return dict(sorted(selected.items()))


def record(path: Path) -> dict[str, int | str]:
    content = path.read_bytes()
    # Git normalizes text when committing and may restore platform-specific line
    # endings on checkout. Record canonical text bytes so hashes survive a clone.
    # Binary files, including the Studio place and screenshots, stay byte-exact.
    if path.suffix.lower() in TEXT_EXTENSIONS or path.name in TEXT_FILENAMES:
        content = content.replace(b"\r\n", b"\n")
    return {"bytes": len(content), "sha256": hashlib.sha256(content).hexdigest()}


def validate_content(files: dict[str, Path], root: Path) -> None:
    # Scan selected text only; rejected content is never printed.
    errors: list[str] = []
    for name, path in files.items():
        content = path.read_bytes()
        if len(content) > 100 * 1024 * 1024:
            errors.append(f"File exceeds the regular GitHub file limit: {name}")
        if path.suffix.lower() not in TEXT_EXTENSIONS:
            continue
        if any(pattern.search(content) for pattern in SECRET_PATTERNS):
            errors.append(f"Potential credential format; inspect locally: {name}")
        if path.suffix.lower() != ".md":
            continue
        text = content.decode("utf-8-sig")
        # Inline Markdown links and images; ignore external URLs and anchor-only links.
        for target in re.findall(r"\[[^\]]+\]\(([^)]+)\)", text):
            target = target.strip()
            if target.startswith("<"):
                target = target[1:].split(">", 1)[0]
            else:
                target = target.split(' "', 1)[0]
            if not target or target.startswith("#") or re.match(r"[a-zA-Z][\w+.-]*:", target):
                continue
            local = unquote(target.split("#", 1)[0].split("?", 1)[0])
            destination = ((root / local.lstrip("/")) if local.startswith("/")
                           else path.parent / local).resolve()
            if not destination.is_relative_to(root) or not destination.exists():
                errors.append(f"Missing or out-of-snapshot Markdown link: {name} -> {target}")
    require(not errors, "\n".join(errors))


def verify(output: Path, source_files: dict[str, Path]) -> dict:
    manifest_path = output / MANIFEST
    require(manifest_path.is_file(), "No showcase manifest found at the selected output")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    expected = manifest["files"]
    require(manifest["schema"] == 2 and manifest.get("hash_format") == "sha256-lf-text",
            "Unsupported manifest schema; prepare a fresh output with this exporter")
    require(set(expected) == set(source_files), "Source selection changed; prepare a fresh output folder")
    actual: dict[str, Path] = {}
    for folder, dirs, files in os.walk(output, followlinks=False):
        dirs[:] = [d for d in dirs if d != ".git"]
        for directory in dirs:
            require(not (Path(folder) / directory).is_symlink(), "Unexpected symlink directory in output")
        for filename in files:
            path = Path(folder) / filename
            relative = path.relative_to(output).as_posix()
            if relative == MANIFEST:
                continue
            require(not path.is_symlink(), f"Unexpected symlink file in output: {relative}")
            actual[relative] = path
    require(set(actual) == set(expected), "Output contains missing or unexpected files")
    for name, metadata in expected.items():
        require(record(actual[name]) == metadata, f"Output integrity mismatch: {name}")
        require(record(source_files[name]) == metadata, f"Source changed after export: {name}")
    require(manifest["file_count"] == len(actual), "Manifest file count mismatch")
    require(manifest["total_bytes"] == sum(item["bytes"] for item in expected.values()),
            "Manifest byte count mismatch")
    validate_content(actual, output)
    mapping = json.loads((output / "earth.project.json").read_text(encoding="utf-8"))

    def check_mapping(value: object) -> None:
        if isinstance(value, dict):
            if "$path" in value:
                destination = (output / value["$path"]).resolve()
                require(destination.is_relative_to(output) and destination.exists(),
                        f"Missing or invalid Roblox project path: {value['$path']}")
            for child in value.values():
                check_mapping(child)
        elif isinstance(value, list):
            for child in value:
                check_mapping(child)

    check_mapping(mapping)
    return manifest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Path(".publication/copernicus"),
                        help="Fresh output directory inside .publication (relative to the project root)")
    parser.add_argument("--check", action="store_true", help="Verify the existing output without writing")
    args = parser.parse_args()
    output = (SOURCE / args.output).resolve()
    publication = (SOURCE / ".publication").resolve()
    require(output.is_relative_to(publication) and output != publication,
            "Choose an output folder strictly inside this project's .publication directory")
    source_files = selected_files()
    if not args.check:
        require(not output.exists(), "Output already exists; use --check or choose a fresh --output")
        # Validate size and credential formats before copying. Link validation uses
        # the completed export so excluded files cannot satisfy a documentation link.
        validate_content(source_files, SOURCE)
        output.mkdir(parents=True)
        records = {}
        for name, source in source_files.items():
            destination = output / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, destination)
            records[name] = record(destination)
        manifest = {
            "schema": 2,
            "hash_format": "sha256-lf-text",
            "project": "Copernicus paused prototype showcase",
            "file_count": len(records),
            "total_bytes": sum(item["bytes"] for item in records.values()),
            "files": records,
        }
        (output / MANIFEST).write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    manifest = verify(output, source_files)
    print(f"Verified {manifest['file_count']} selected files "
          f"({manifest['total_bytes'] / 1024 / 1024:.2f} MiB), plus {MANIFEST}.")
    print(f"Output: {output}")
    print("Checked LF-normalized text hashes, exact binary hashes, file selection, credential formats, links, and Roblox paths.")
    print("No Git staging, commits, pushes, or deployments performed.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError) as error:
        print(f"Showcase preparation stopped: {error}", file=sys.stderr)
        sys.exit(1)
