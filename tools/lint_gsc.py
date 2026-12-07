#!/usr/bin/env python3
"""Strict GSC linter for scripts/r1/ and custom GSC overlays.
Checks:
  - No ternary (? :) operator (raw IW GSC compiler lacks it; cod-scripting §5.1)
  - Max function length (default 60 LOC) and max brace nesting depth (default 3)
  - Warn/fail on developer-only println() instead of codolprintln() (cod-scripting §5.7)
SPDX-License-Identifier: AGPL-3.0-or-later
"""
import argparse
import os
import re
import sys

FUNC_RE = re.compile(r"^([A-Za-z_]\w*)\s*\([^)]*\)\s*$")
TERNARY_RE = re.compile(r"\?[^?]*:")
PRINTLN_RE = re.compile(r"\bprintln\s*\(")

def strip_comments_and_strings(line, in_block):
    out = []
    i = 0
    n = len(line)
    in_str = False
    while i < n:
        if in_block:
            end = line.find("*/", i)
            if end == -1:
                return "", True
            i = end + 2
            in_block = False
            continue
        if in_str:
            if line[i] == "\\" and i + 1 < n:
                i += 2
                continue
            if line[i] == '"':
                in_str = False
            i += 1
            continue
        if line[i:i+2] == "//":
            break
        if line[i:i+2] == "/*":
            in_block = True
            i += 2
            continue
        if line[i] == '"':
            in_str = True
            i += 1
            continue
        out.append(line[i])
        i += 1
    return "".join(out), in_block

def lint_file(path, max_loc, max_nest, allow_println):
    errors = []
    with open(path, "r", encoding="utf-8", errors="ignore") as f:
        lines = f.readlines()

    in_block = False
    depth = 0
    cur_func = None
    func_start = 0
    func_max_depth = 0

    for lineno, raw in enumerate(lines, 1):
        code, in_block = strip_comments_and_strings(raw, in_block)
        stripped = code.strip()
        if not stripped:
            continue

        if TERNARY_RE.search(code):
            errors.append(f"{path}:{lineno}: forbidden ternary operator (use explicit if/else)")

        if not allow_println and PRINTLN_RE.search(code):
            errors.append(f"{path}:{lineno}: use codolprintln() instead of developer-only println()")

        if depth == 0:
            m = FUNC_RE.match(stripped)
            if m:
                cur_func = m.group(1)
                func_start = lineno
                func_max_depth = 0

        opens = code.count("{")
        closes = code.count("}")
        depth += opens
        if cur_func is not None and depth > func_max_depth:
            func_max_depth = depth
        depth -= closes
        if depth < 0:
            depth = 0

        if cur_func is not None and depth == 0 and closes > 0:
            length = lineno - func_start + 1
            if length > max_loc:
                errors.append(f"{path}:{func_start}: {cur_func}() is {length} LOC (limit {max_loc})")
            # depth 1 is the function body itself; nesting inside body is func_max_depth - 1
            body_nest = max(0, func_max_depth - 1)
            if body_nest > max_nest:
                errors.append(f"{path}:{func_start}: {cur_func}() nesting depth {body_nest} (limit {max_nest})")
            cur_func = None

    return errors

def main():
    ap = argparse.ArgumentParser(description="Lint CoDOL GSC scripts")
    ap.add_argument("paths", nargs="*", default=["scripts/r1"])
    ap.add_argument("--max-loc", type=int, default=60)
    ap.add_argument("--max-nest", type=int, default=3)
    ap.add_argument("--allow-println", action="store_true")
    args = ap.parse_args()

    all_errors = []
    checked = 0
    for target in args.paths:
        if os.path.isfile(target):
            checked += 1
            all_errors.extend(lint_file(target, args.max_loc, args.max_nest, args.allow_println))
        elif os.path.isdir(target):
            for dp, _, fns in os.walk(target):
                for fn in sorted(fns):
                    if fn.endswith((".gsc", ".gsh")):
                        checked += 1
                        p = os.path.join(dp, fn)
                        all_errors.extend(lint_file(p, args.max_loc, args.max_nest, args.allow_println))
    for e in all_errors:
        print(e)
    print(f"lint_gsc: checked {checked} file(s), {len(all_errors)} issue(s)")
    return 1 if all_errors else 0

if __name__ == "__main__":
    sys.exit(main())
