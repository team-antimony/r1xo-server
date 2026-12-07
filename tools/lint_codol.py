#!/usr/bin/env python3
"""AI-guardrail static linter for src/codol/ (C11).
1. Rejects inline suppression comments (NOLINT, #pragma GCC diagnostic ignored).
2. Optionally invokes clang-tidy on specified files using compile_commands.json.
SPDX-License-Identifier: AGPL-3.0-or-later
"""
import argparse
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SUPPRESS_RE = re.compile(r"\bNOLINT\b|#\s*pragma\s+(?:GCC|clang)\s+diagnostic\s+ignored\b")

def check_suppressions(paths):
    hits = []
    for p in paths:
        with open(p, "r", encoding="utf-8", errors="ignore") as f:
            for lineno, line in enumerate(f, 1):
                if SUPPRESS_RE.search(line):
                    rel = os.path.relpath(p, ROOT).replace("\\", "/")
                    hits.append(f"{rel}:{lineno}: banned inline linter suppression")
    return hits

def collect_files(targets):
    out = []
    for t in targets:
        p = t if os.path.isabs(t) else os.path.join(ROOT, t)
        if os.path.isfile(p):
            out.append(p)
        elif os.path.isdir(p):
            for dp, _, fns in os.walk(p):
                for fn in sorted(fns):
                    if fn.endswith((".c", ".cpp", ".h")):
                        out.append(os.path.join(dp, fn))
    return out

def main():
    ap = argparse.ArgumentParser(description="Lint src/codol/ with AI guardrails")
    ap.add_argument("paths", nargs="*", default=["src/codol"])
    ap.add_argument("--clang-tidy", action="store_true", help="Run clang-tidy on .c/.cpp targets")
    args = ap.parse_args()

    files = collect_files(args.paths)
    hits = check_suppressions(files)
    for h in hits:
        print(h)

    rc = 1 if hits else 0
    if args.clang_tidy:
        ct = shutil.which("clang-tidy")
        if not ct:
            print("clang-tidy not found on PATH", file=sys.stderr)
            return 1
        db = os.path.join(ROOT, "compile_commands.json")
        if not os.path.exists(db):
            subprocess.check_call([sys.executable, os.path.join(ROOT, "tools", "gen_compile_db.py")])
        c_files = [f for f in files if f.endswith((".c", ".cpp"))]
        if c_files:
            cmd = [ct, "-p", ROOT] + c_files
            res = subprocess.run(cmd)
            if res.returncode != 0:
                rc = res.returncode
    print(f"lint_codol: scanned {len(files)} file(s), {len(hits)} suppression violation(s)")
    return rc

if __name__ == "__main__":
    sys.exit(main())
