#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Generate or verify a Silvex v0 checksum-pinned EngineManifest JSON file."""
import argparse
import hashlib
import json
import pathlib
import sys


def sha256_file(path: pathlib.Path) -> tuple[str, int]:
    h = hashlib.sha256()
    total = 0
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
            total += len(chunk)
    return h.hexdigest(), total


def parse_component(spec: str, base_url: str) -> tuple[str, dict]:
    # Format: name:kind:path[:into[:optional[:acceptance]]]
    parts = spec.split(":")
    if len(parts) < 3:
        raise ValueError(f"Expected name:kind:path[:into[:optional[:acceptance]]], got: {spec}")
    name, kind, file_path = parts[0], parts[1], pathlib.Path(parts[2])
    if not file_path.is_file():
        raise FileNotFoundError(f"Component file not found: {file_path}")
    into = parts[3] if len(parts) >= 4 and parts[3] else ("engine" if kind == "engine" else f"renderers/{name}/wine")
    optional = len(parts) >= 5 and parts[4].lower() in ("1", "true", "yes", "optional")
    acceptance = parts[5] if len(parts) >= 6 and parts[5] else None
    digest, size = sha256_file(file_path)
    url = f"{base_url.rstrip('/')}/{file_path.name}" if base_url else file_path.resolve().as_uri()
    comp: dict = {
        "kind": kind,
        "url": url,
        "sha256": digest,
        "size": size,
        "extract": {"into": into},
    }
    if optional:
        comp["optional"] = True
    if acceptance:
        comp["acceptance"] = acceptance
    return name, comp


def verify_manifest(path: pathlib.Path) -> int:
    data = json.loads(path.read_text(encoding="utf-8"))
    for req in ("id", "displayName", "arch", "minMacOS", "components"):
        if req not in data:
            print(f"MISSING required field: {req}", file=sys.stderr)
            return 1
    if not isinstance(data["components"], dict) or not data["components"]:
        print("EMPTY components map", file=sys.stderr)
        return 1
    for name, comp in data["components"].items():
        digest = comp.get("sha256", "")
        if len(digest) != 64 or any(c not in "0123456789abcdefABCDEF" for c in digest):
            print(f"INVALID sha256 for component '{name}': {digest}", file=sys.stderr)
            return 1
        url = comp.get("url", "")
        if not (url.startswith("https://") or url.startswith("http://") or url.startswith("file://")):
            print(f"INVALID url for component '{name}': {url}", file=sys.stderr)
            return 1
        if url.startswith("file://"):
            local = pathlib.Path(url[7:])
            if local.is_file():
                actual, size = sha256_file(local)
                if actual.lower() != digest.lower():
                    print(f"SHA256 mismatch for '{name}': expected {digest}, got {actual}", file=sys.stderr)
                    return 1
                if comp.get("size") is not None and comp["size"] != size:
                    print(f"SIZE mismatch for '{name}': expected {comp['size']}, got {size}", file=sys.stderr)
                    return 1
    print(f"OK · {path.name} ({data['id']}, {len(data['components'])} components)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Build or verify Silvex v0 engine manifests.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    g = sub.add_parser("build", help="Emit a manifest JSON from component archives.")
    g.add_argument("--id", required=True)
    g.add_argument("--name", required=True)
    g.add_argument("--arch", default="x86_64", choices=("x86_64", "arm64"))
    g.add_argument("--min-macos", default="14.0")
    g.add_argument("--default-renderer", default="d3dmetal")
    g.add_argument("--base-url", default="")
    g.add_argument("--requires", action="append", default=[])
    g.add_argument("--component", action="append", required=True, help="name:kind:path[:into[:optional[:acceptance]]]")
    g.add_argument("--out", required=True)

    v = sub.add_parser("verify", help="Validate manifest schema and local file:// checksums.")
    v.add_argument("manifest")

    args = parser.parse_args()
    if args.cmd == "verify":
        return verify_manifest(pathlib.Path(args.manifest))

    components = {}
    for spec in args.component:
        name, comp = parse_component(spec, args.base_url)
        components[name] = comp
    requires = args.requires or (["rosetta2"] if args.arch == "x86_64" else [])
    manifest = {
        "id": args.id,
        "displayName": args.name,
        "arch": args.arch,
        "minMacOS": args.min_macos,
        "requires": requires,
        "defaultRenderer": args.default_renderer,
        "components": components,
    }
    out = pathlib.Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"Wrote {out} ({len(components)} components)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
