#!/usr/bin/env python3
"""Generate compile_commands.json for src/codol/ so clang-tidy matches MinGW32 -m32.
SPDX-License-Identifier: AGPL-3.0-or-later
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CODOL_AREAS = [
    "",
    "net",
    "snapshot",
    "player",
    "weapon",
    "vehicle",
    "script",
    "assets",
    "assets/v461",
    "collision",
    "stats",
    "r319",
    "r319/pmweapon",
]

def build_entries():
    inc_flags = ["-Isrc"] + [
        f"-Isrc/codol/{a}" if a else "-Isrc/codol" for a in CODOL_AREAS
    ]
    defines = [
        "-DIW4OL_UPDATE",
        "-DCODOL_SERVER",
        "-DCODOL_DEBUG_BUILD=1",
        "-DWINVER=0x501",
    ]
    common = [
        "-m32",
        "-msse2",
        "-mfpmath=sse",
        "-Wall",
        "-Wextra",
        "-Wswitch-enum",
        "-fno-strict-aliasing",
    ] + inc_flags + defines

    entries = []
    for area in CODOL_AREAS:
        d = os.path.join(ROOT, "src", "codol", area) if area else os.path.join(ROOT, "src", "codol")
        if not os.path.isdir(d):
            continue
        for fn in sorted(os.listdir(d)):
            if not fn.endswith((".c", ".cpp")):
                continue
            full = os.path.join(d, fn)
            rel = os.path.relpath(full, ROOT).replace("\\", "/")
            is_cpp = fn.endswith(".cpp")
            compiler = "clang++" if is_cpp else "clang"
            std = "-std=gnu++11" if is_cpp else "-std=gnu11"
            args = [compiler, std, "--target=i686-w64-mingw32"] + common + ["-c", rel]
            entries.append({
                "directory": ROOT.replace("\\", "/"),
                "file": rel,
                "arguments": args,
            })
    return entries

def main():
    out_path = os.path.join(ROOT, "compile_commands.json")
    entries = build_entries()
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(entries, f, indent=2)
        f.write("\n")
    print(f"Wrote {len(entries)} entries to {out_path}")
    return 0

if __name__ == "__main__":
    sys.exit(main())
