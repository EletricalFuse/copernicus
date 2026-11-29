"""Import individually exported Inner crowns, using the recorded export transforms."""
import argparse
import json
import math
from pathlib import Path


def read_obj(path):
    positions, normals, uvs, triangles = [], [], [], []
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        fields = line.split()
        if not fields or fields[0].startswith("#"):
            continue
        kind, values = fields[0], fields[1:]
        if kind in ("v", "vn", "vt"):
            target, count = {"v": (positions, 3), "vn": (normals, 3), "vt": (uvs, 2)}[kind]
            point = [float(v) for v in values[:count]]
            if len(point) != count or not all(math.isfinite(v) for v in point):
                raise ValueError(f"Invalid {kind} in {path}")
            target.append(point)
        elif kind == "f":
            corners = []
            for value in values:
                ids = value.split("/")
                corner = []
                for index, length in enumerate((len(positions), len(uvs), len(normals))):
                    raw = int(ids[index]) if index < len(ids) and ids[index] else 0
                    resolved = length + raw + 1 if raw < 0 else raw
                    if resolved < 0 or resolved > length or (index == 0 and resolved == 0):
                        raise ValueError(f"Invalid face index in {path}")
                    corner.append(resolved)
                corners.append(corner)
            if len(corners) < 3:
                raise ValueError(f"Invalid face in {path}")
            for index in range(1, len(corners) - 1):
                face = (corners[0], corners[index], corners[index + 1])
                triangles.append([c[0] for c in face] + [c[2] for c in face] + [c[1] for c in face])
    if not positions or not triangles:
        raise ValueError(f"Empty geometry: {path}")
    return {"Positions": positions, "Normals": normals, "UVs": uvs, "Triangles": triangles}


def lua(value):
    if isinstance(value, dict):
        return "{" + ",".join(f"[{json.dumps(k)}]={lua(v)}" for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "{" + ",".join(map(lua, value)) + "}"
    return json.dumps(value, allow_nan=False)


def main():
    root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", type=Path, default=root / "resources/foliage")
    parser.add_argument("--manifest", type=Path, default=root / "resources/foliage/export-transforms.json")
    parser.add_argument("--output", type=Path, default=root / "ReplicatedStorage/Foliage/CanopyGeometry.luau")
    args = parser.parse_args()
    manifest = json.loads(args.manifest.read_text())
    variants = {}
    for index in range(1, 6):
        name = f"Pine_{index}_Inner"
        data = read_obj(args.input / f"{name}.obj")
        data.update(ExportCFrame=manifest[name]["CFrame"], ExportSize=manifest[name]["Size"])
        if len(data["Positions"]) > 59700 or len(data["Triangles"]) > 19900:
            raise ValueError(f"One crown exceeds test batch limits: {name}")
        variants[name] = data
        print(f"{name}: {len(data['Positions'])} vertices / {len(data['Triangles'])} triangles")
    args.output.write_text("--!strict\n-- Generated from authored OBJ crowns; do not edit.\nreturn " + lua({"Version": 1, "Variants": variants}) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
