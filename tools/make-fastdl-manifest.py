#!/usr/bin/env python3
"""Generate a versioned FastDL manifest.json for a CoD Online 3.19 client mod or usermap folder.

Usage:
    python tools/make-fastdl-manifest.py mods/my_mod
    python tools/make-fastdl-manifest.py usermaps/mp_custom
    python tools/make-fastdl-manifest.py <dir> [--kind mod|usermap] [--name <name>] [--out <path>]

Only files with extensions allowed by r1-mod's FastDL client are included:
  .ff, .iwi, .iwd, .gfx, .cfg, .wav, .mp3, .txt, and extensionless streamed models under models/.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import sys

ALLOWED_EXTS = {'.ff', '.iwi', '.iwd', '.gfx', '.cfg', '.wav', '.mp3', '.txt'}
SAFE_NAME_RE = re.compile(r'^[A-Za-z0-9_.-]+$')


def is_allowed_relative(rel_posix: str) -> bool:
    if not rel_posix or rel_posix.startswith('/') or '..' in rel_posix.split('/'):
        return False
    if rel_posix == 'manifest.json':
        return False
    low = rel_posix.lower()
    _, ext = os.path.splitext(low)
    if ext in ALLOWED_EXTS:
        return True
    # Extensionless 3.19 streamed XModels live directly under models/
    parts = low.split('/')
    if len(parts) == 2 and parts[0] == 'models' and ext == '' and SAFE_NAME_RE.match(parts[1]):
        return True
    return False


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def build_manifest(root: Path, kind: str, name: str) -> dict:
    if not SAFE_NAME_RE.match(name) or '..' in name:
        raise ValueError(f'unsafe package name: {name!r}')
    files = []
    for dp, dns, fns in os.walk(root):
        dns.sort()
        for fn in sorted(fns):
            full = Path(dp) / fn
            rel = full.relative_to(root).as_posix()
            if not is_allowed_relative(rel):
                continue
            files.append({
                'path': rel,
                'size': full.stat().st_size,
                'sha256': sha256_file(full),
            })
    return {
        'version': 1,
        'kind': kind,
        'name': name,
        'files': files,
    }


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('directory', type=Path, help='mod or usermap directory')
    ap.add_argument('--kind', choices=('mod', 'usermap'), default=None)
    ap.add_argument('--name', default=None)
    ap.add_argument('--out', type=Path, default=None)
    args = ap.parse_args(argv)

    root = args.directory.resolve()
    if not root.is_dir():
        print(f'error: not a directory: {root}', file=sys.stderr)
        return 1
    kind = args.kind or ('usermap' if root.parent.name.lower() == 'usermaps' else 'mod')
    name = args.name or root.name
    out = args.out or (root / 'manifest.json')

    manifest = build_manifest(root, kind, name)
    out.write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8')
    total = sum(e['size'] for e in manifest['files'])
    print(f'wrote {out} ({len(manifest["files"])} files, {total} bytes)')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
