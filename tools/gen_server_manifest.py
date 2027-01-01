#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Generate and verify r1xo-server / r1xo-listen binary+version hash manifests.

Prevents filetype/filename renaming and mismatched binary/version runs before
users submit bug reports against incorrect versions.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path


def sha256_file(path: Path) -> tuple[str, int]:
    h = hashlib.sha256()
    total = 0
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
            total += len(chunk)
    return h.hexdigest().lower(), total


def compute_version_hash(component: str, version: str, binary_name: str, binary_sha256: str) -> str:
    payload = f"{component}|{version}|{binary_name}|{binary_sha256.lower()}".encode("utf-8")
    return hashlib.sha256(payload).hexdigest().lower()


def read_server_version(repo_root: Path) -> str:
    hdr = repo_root / "src" / "sys_cod4defs.h"
    text = hdr.read_text(encoding="utf-8", errors="replace")
    m = re.search(r'^\s*#define\s+R1XO_SERVER_VERSION\s+"([^"]+)"', text, re.M)
    if not m:
        raise ValueError(f"R1XO_SERVER_VERSION not found in {hdr}")
    return m.group(1)


def read_git_sha(repo_root: Path) -> str:
    try:
        out = subprocess.check_output(
            ["git", "-C", str(repo_root), "rev-parse", "--short=12", "HEAD"],
            stderr=subprocess.DEVNULL,
            text=True,
        ).strip()
        return out or "unknown"
    except Exception:
        return "unknown"


def generate_manifest(
    binary_path: Path,
    out_path: Path,
    *,
    component: str = "r1xo-server",
    version: str,
    profile: str = "dedicated",
    rel_binary_path: str | None = None,
    git_sha: str = "unknown",
    compat: int = 1,
) -> dict:
    if not binary_path.is_file():
        raise FileNotFoundError(f"Binary not found: {binary_path}")

    binary_name = binary_path.name
    binary_sha256, binary_size = sha256_file(binary_path)
    version_hash = compute_version_hash(component, version, binary_name, binary_sha256)

    if rel_binary_path is None:
        try:
            rel_binary_path = binary_path.resolve().relative_to(out_path.parent.resolve()).as_posix()
        except ValueError:
            rel_binary_path = f"bin/{binary_name}"

    manifest = {
        "schema": 1,
        "component": component,
        "version": version,
        "compat": compat,
        "git_sha": git_sha,
        "binary": {
            "name": binary_name,
            "path": rel_binary_path,
            "profile": profile,
            "size": binary_size,
            "sha256": binary_sha256,
        },
        "version_hash": version_hash,
    }
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def verify_manifest(
    manifest_path: Path,
    *,
    binary_path: Path | None = None,
    expected_component: str = "r1xo-server",
    expected_version: str | None = None,
    expected_binary_name: str | None = None,
) -> tuple[bool, str, dict | None]:
    if not manifest_path.is_file():
        return False, f"Missing manifest: {manifest_path}", None

    try:
        data = json.loads(manifest_path.read_text(encoding="utf-8"))
    except Exception as exc:
        return False, f"Malformed manifest JSON ({manifest_path}): {exc}", None

    if not isinstance(data, dict) or data.get("schema") != 1:
        return False, f"Unsupported manifest schema in {manifest_path}", None

    component = data.get("component")
    version = data.get("version")
    version_hash = data.get("version_hash")
    binary = data.get("binary")
    if (
        not isinstance(component, str)
        or not isinstance(version, str)
        or not isinstance(version_hash, str)
        or not isinstance(binary, dict)
    ):
        return False, f"Missing required manifest fields in {manifest_path}", None

    if component != expected_component:
        return False, f"Component mismatch: expected '{expected_component}', got '{component}'", None

    if expected_version and version != expected_version:
        return (
            False,
            f"Version mismatch: expected v{expected_version}, manifest is v{version}",
            None,
        )

    b_name = binary.get("name")
    b_path = binary.get("path")
    b_sha = binary.get("sha256")
    b_size = binary.get("size")
    if not isinstance(b_name, str) or not isinstance(b_sha, str):
        return False, f"Malformed binary section in {manifest_path}", None

    if expected_binary_name:
        if os.name == "nt":
            if b_name.lower() != expected_binary_name.lower():
                return (
                    False,
                    f"Binary name mismatch: expected '{expected_binary_name}', manifest has '{b_name}'",
                    None,
                )
        elif b_name != expected_binary_name:
            return (
                False,
                f"Binary name mismatch: expected '{expected_binary_name}', manifest has '{b_name}'",
                None,
            )

    expected_vh = compute_version_hash(component, version, b_name, b_sha)
    if version_hash.lower() != expected_vh:
        return False, f"Manifest version_hash mismatch (expected {expected_vh[:16]}..., got {version_hash[:16]}...)", None

    target_bin = binary_path
    if target_bin is None:
        rel = b_path if isinstance(b_path, str) and b_path else f"bin/{b_name}"
        target_bin = manifest_path.parent / rel

    if not target_bin.is_file():
        return False, f"Binary not found: {target_bin}", None

    if os.name == "nt":
        if target_bin.name.lower() != b_name.lower():
            return (
                False,
                f"Binary filename mismatch (renamed?): on disk '{target_bin.name}', manifest expects '{b_name}'",
                None,
            )
    elif target_bin.name != b_name:
        return (
            False,
            f"Binary filename mismatch (renamed?): on disk '{target_bin.name}', manifest expects '{b_name}'",
            None,
        )

    actual_sha, actual_size = sha256_file(target_bin)
    if isinstance(b_size, int) and actual_size != b_size:
        return (
            False,
            f"Binary size mismatch for {b_name} v{version}: expected {b_size} bytes, got {actual_size}",
            None,
        )
    if actual_sha != b_sha.lower():
        return (
            False,
            f"Binary SHA-256 mismatch for {b_name} v{version}: expected {b_sha[:16]}..., got {actual_sha[:16]}...",
            None,
        )

    return True, f"OK: {component} {b_name} v{version} sha256={actual_sha[:12]} vh={expected_vh[:12]}", data


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    g = sub.add_parser("generate", help="Generate manifest.json for a server or listen binary")
    g.add_argument("--binary", required=True, type=Path, help="Path to r1xo_dedrun.exe or r1xo-listen.dll")
    g.add_argument("--out", required=True, type=Path, help="Output manifest.json path")
    g.add_argument("--component", default="r1xo-server", help="Component name (r1xo-server or r1xo-listen)")
    g.add_argument("--version", default="", help="SemVer string (defaults to R1XO_SERVER_VERSION)")
    g.add_argument("--profile", default="dedicated", help="Build profile (dedicated, worker, listen)")
    g.add_argument("--rel-path", default="", help="Relative binary path recorded in manifest")
    g.add_argument("--repo", type=Path, default=Path(__file__).resolve().parent.parent, help="r1xo-server repo root")
    g.add_argument("--compat", type=int, default=1, help="r1_compat protocol version")

    v = sub.add_parser("verify", help="Verify manifest.json against the binary on disk")
    v.add_argument("manifest", type=Path, help="Path to manifest.json (or directory containing it)")
    v.add_argument("--binary", type=Path, default=None, help="Override path to binary to verify")
    v.add_argument("--component", default="r1xo-server", help="Expected component name")
    v.add_argument("--version", default="", help="Expected SemVer string")
    v.add_argument("--binary-name", default="", help="Expected canonical binary filename")

    args = parser.parse_args(argv)

    if args.cmd == "generate":
        version = args.version or read_server_version(args.repo)
        git_sha = read_git_sha(args.repo)
        rel_path = args.rel_path or None
        m = generate_manifest(
            args.binary,
            args.out,
            component=args.component,
            version=version,
            profile=args.profile,
            rel_binary_path=rel_path,
            git_sha=git_sha,
            compat=args.compat,
        )
        print(
            f"[manifest] wrote {args.out} ({m['component']} {m['binary']['name']} "
            f"v{m['version']} sha256={m['binary']['sha256'][:12]} vh={m['version_hash'][:12]})"
        )
        return 0

    mpath = args.manifest / "manifest.json" if args.manifest.is_dir() else args.manifest
    ok, msg, _ = verify_manifest(
        mpath,
        binary_path=args.binary,
        expected_component=args.component,
        expected_version=args.version or None,
        expected_binary_name=args.binary_name or None,
    )
    print(msg, file=sys.stdout if ok else sys.stderr)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
