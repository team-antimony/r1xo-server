#!/usr/bin/env python3
"""Strict GSC linter for scripts/r1xo/ and custom GSC overlays.
Checks:
  - No ternary (? :) operator (raw IW GSC compiler lacks it; cod-scripting §5.1)
  - No JS/Python syntax leaks (===, !==, var/let/const, function foo(, .push(, .length)
  - No invalid numeric hudelem.font strings (.font = "4" / "1"; must use named fonts)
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
STRICT_EQ_RE = re.compile(r"(?:===|!==)")
JS_VAR_RE = re.compile(r"\b(?:var|let|const)\s+[A-Za-z_]\w*\s*=")
JS_FUNC_RE = re.compile(r"^\s*function\s+[A-Za-z_]\w*\s*\(")
JS_PUSH_RE = re.compile(r"\.push\s*\(")
NUMERIC_FONT_RE = re.compile(r'\.font\s*=\s*"[0-9]+"\s*;')


def strip_comments_keep_strings(line, in_block):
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
            out.append(line[i])
            if line[i] == "\\" and i + 1 < n:
                out.append(line[i + 1])
                i += 2
                continue
            if line[i] == '"':
                in_str = False
            i += 1
            continue
        if line[i:i + 2] == "//":
            break
        if line[i:i + 2] == "/*":
            in_block = True
            i += 2
            continue
        if line[i] == '"':
            in_str = True
            out.append(line[i])
            i += 1
            continue
        out.append(line[i])
        i += 1
    return "".join(out), in_block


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
        if line[i:i + 2] == "//":
            break
        if line[i:i + 2] == "/*":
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


def lint_lines(lines, path, max_loc=60, max_nest=3, allow_println=False,
               forbid_numeric_font=True):
    errors = []
    in_block = False
    in_block_raw = False
    depth = 0
    cur_func = None
    func_start = 0
    func_max_depth = 0

    for lineno, raw in enumerate(lines, 1):
        code, in_block = strip_comments_and_strings(raw, in_block)
        code_with_str, in_block_raw = strip_comments_keep_strings(raw, in_block_raw)
        stripped = code.strip()
        if not stripped:
            continue

        if TERNARY_RE.search(code):
            errors.append(f"{path}:{lineno}: forbidden ternary operator (use explicit if/else)")

        if STRICT_EQ_RE.search(code):
            errors.append(f"{path}:{lineno}: forbidden JS strict equality (use == or !=)")

        if JS_VAR_RE.search(code):
            errors.append(f"{path}:{lineno}: forbidden JS var/let/const declaration")

        if JS_FUNC_RE.search(code):
            errors.append(f"{path}:{lineno}: forbidden 'function' keyword (IW GSC omits it)")

        if JS_PUSH_RE.search(code):
            errors.append(f"{path}:{lineno}: forbidden .push() (use arr[arr.size] = item)")

        if forbid_numeric_font and NUMERIC_FONT_RE.search(code_with_str):
            errors.append(
                f"{path}:{lineno}: invalid numeric hudelem.font string "
                "(use named font: default/big/bigfixed/small/smallfixed/objective/font8..font15)"
            )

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
            if max_loc > 0 and length > max_loc:
                errors.append(f"{path}:{func_start}: {cur_func}() is {length} LOC (limit {max_loc})")
            body_nest = max(0, func_max_depth - 1)
            if max_nest > 0 and body_nest > max_nest:
                errors.append(f"{path}:{func_start}: {cur_func}() nesting depth {body_nest} (limit {max_nest})")
            cur_func = None

    return errors


def lint_file(path, max_loc=60, max_nest=3, allow_println=False, forbid_numeric_font=True):
    with open(path, "r", encoding="utf-8", errors="ignore") as f:
        lines = f.readlines()
    return lint_lines(
        lines, path, max_loc=max_loc, max_nest=max_nest,
        allow_println=allow_println, forbid_numeric_font=forbid_numeric_font,
    )


def main():
    ap = argparse.ArgumentParser(description="Lint CoDOL GSC scripts")
    ap.add_argument("paths", nargs="*", default=["scripts/r1xo"])
    ap.add_argument("--max-loc", type=int, default=60)
    ap.add_argument("--max-nest", type=int, default=3)
    ap.add_argument("--syntax-only", action="store_true",
                    help="Skip LOC and nesting limits; enforce VM syntax/dialect errors only")
    ap.add_argument("--allow-println", action="store_true")
    ap.add_argument("--forbid-numeric-font", action="store_true", default=True,
                    help="Reject numeric hudelem.font = \"1\"/\"4\" strings (default: on)")
    ap.add_argument("--allow-legacy-numeric-font", action="store_true",
                    help="Temporarily allow pre-existing numeric hudelem.font strings in full overlay scan")
    args = ap.parse_args()

    max_loc = 0 if args.syntax_only else args.max_loc
    max_nest = 0 if args.syntax_only else args.max_nest
    forbid_numeric_font = not args.allow_legacy_numeric_font

    all_errors = []
    checked = 0
    for target in args.paths:
        if os.path.isfile(target):
            checked += 1
            all_errors.extend(lint_file(
                target, max_loc, max_nest, args.allow_println, forbid_numeric_font
            ))
        elif os.path.isdir(target):
            for dp, _, fns in os.walk(target):
                for fn in sorted(fns):
                    if fn.endswith((".gsc", ".gsh")):
                        checked += 1
                        p = os.path.join(dp, fn)
                        all_errors.extend(lint_file(
                            p, max_loc, max_nest, args.allow_println, forbid_numeric_font
                        ))
    for e in all_errors:
        print(e)
    print(f"lint_gsc: checked {checked} file(s), {len(all_errors)} issue(s)")
    return 1 if all_errors else 0


if __name__ == "__main__":
    sys.exit(main())
