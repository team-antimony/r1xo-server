#!/usr/bin/env python3
"""Compare the server's GSC roots against the retail-164 native script reference.

Read-only. Writes its report under obj/compare-native/ (ignored by git).

Usage (defaults match D:\\r1xo-dev):
    python tools/compare_native_scripts.py
    python tools/compare_native_scripts.py --ours-dir ... --base-dir ... \
        --reference-dir ... --out-dir ...

Statuses:
    identical   byte-identical
    crlf        same text after normalising line endings
    comment     same code after stripping comments (code lines equal)
    codediff    substantive code difference
    only-ours   path absent from the reference
    via-base    native-only path served by the 1.1.1.13 base root
    missing     native-only path absent from both live roots
"""

from __future__ import annotations

import argparse
import collections
import difflib
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEV = os.path.dirname(os.path.dirname(ROOT))  # D:\r1xo-dev

DEFAULT_OURS = os.path.join(ROOT, "scripts", "overlay319")
DEFAULT_BASE = os.path.join(DEV, "r1xo-server", "server", "data", "scripts")
DEFAULT_REF = r"D:\call-of-duty-files\reference\dumps\codol-retail164-native"
DEFAULT_OUT = os.path.join(ROOT, "obj", "compare-native")

TEXT_EXT = {".gsc", ".txt", ".csv", ".atr", ".json"}


def norm(data: bytes) -> bytes:
    return data.replace(b"\r\n", b"\n").replace(b"\r", b"\n")


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    return text


def code_lines(path: str) -> list[str]:
    text = norm(open(path, "rb").read()).decode("utf-8", "replace")
    text = strip_comments(text)
    return [re.sub(r"\s+", " ", line).strip() for line in text.splitlines() if line.strip()]


def walk(root: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for dirpath, _dirnames, filenames in os.walk(root):
        for name in filenames:
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, root).replace("\\", "/")
            out[rel] = full
    return out


def path_key(rel: str) -> str:
    """Canonical no-extension, forward-slash script path."""
    return os.path.splitext(rel)[0].replace("\\", "/")


def scan_references(roots: dict[str, str]) -> dict[str, list[str]]:
    """Map canonical script path -> files that reference it.

    Recognises `#include path;`, `#using_animtree path;` and `path::function`
    with either slash direction. Comments are stripped first so documentation
    examples do not count.
    """
    refs: dict[str, list[str]] = collections.defaultdict(list)
    include_re = re.compile(r"^\s*#\s*(?:include|using_animtree|animtree)\s+([^\s;]+)", re.M)
    call_re = re.compile(r"([A-Za-z0-9_./\\-]+)::")
    for rel, full in roots.items():
        try:
            text = norm(open(full, "rb").read()).decode("utf-8", "replace")
        except OSError:
            continue
        text = strip_comments(text)
        found = set(include_re.findall(text))
        found.update(call_re.findall(text))
        for raw in found:
            key = raw.replace("\\", "/").strip().lower()
            if key.endswith(".gsc"):
                key = key[:-4]
            refs[key].append(rel)
    for key in refs:
        refs[key] = sorted(set(refs[key]))
    return refs


def classify(ours: dict[str, str], base: dict[str, str], ref: dict[str, str]):
    shared = sorted(set(ours) & set(ref))
    only_ours = sorted(set(ours) - set(ref))
    only_ref = sorted(set(ref) - set(ours))

    rows: dict[str, dict] = {}
    for rel in shared:
        a = open(ours[rel], "rb").read()
        b = open(ref[rel], "rb").read()
        if a == b:
            status, dele, add, hunks = "identical", 0, 0, 0
        elif norm(a) == norm(b):
            status, dele, add, hunks = "crlf", 0, 0, 0
        elif rel.lower().endswith(".gsc") and code_lines(ours[rel]) == code_lines(ref[rel]):
            status, dele, add, hunks = "comment", 0, 0, 0
        else:
            ol = code_lines(ours[rel])
            rl = code_lines(ref[rel])
            sm = difflib.SequenceMatcher(None, ol, rl)
            dele = add = hunks = 0
            for tag, i1, i2, j1, j2 in sm.get_opcodes():
                if tag != "equal":
                    hunks += 1
                    dele += i2 - i1
                    add += j2 - j1
            status = "codediff"
        rows[rel] = {
            "status": status,
            "ours_lines": len(code_lines(ours[rel])) if rel.lower().endswith(".gsc") else 0,
            "ref_lines": len(code_lines(ref[rel])) if rel.lower().endswith(".gsc") else 0,
            "removed": dele,
            "added": add,
            "hunks": hunks,
        }

    for rel in only_ours:
        rows[rel] = {"status": "only-ours", "ours_lines": len(code_lines(ours[rel])) if rel.lower().endswith(".gsc") else 0,
                     "ref_lines": 0, "removed": 0, "added": 0, "hunks": 0}
    for rel in only_ref:
        if rel in base:
            a = open(base[rel], "rb").read()
            b = open(ref[rel], "rb").read()
            if a == b:
                status = "via-base-identical"
            elif norm(a) == norm(b):
                status = "via-base-crlf"
            else:
                ol = code_lines(base[rel]) if rel.lower().endswith(".gsc") else []
                rl = code_lines(ref[rel]) if rel.lower().endswith(".gsc") else []
                sm = difflib.SequenceMatcher(None, ol, rl)
                dele = add = 0
                for tag, i1, i2, j1, j2 in sm.get_opcodes():
                    if tag != "equal":
                        dele += i2 - i1
                        add += j2 - j1
                status = "via-base-codediff"
        else:
            status = "missing"
        rows[rel] = {"status": status,
                     "ours_lines": len(code_lines(base[rel])) if rel in base and rel.lower().endswith(".gsc") else 0,
                     "ref_lines": len(code_lines(ref[rel])) if rel.lower().endswith(".gsc") else 0,
                     "removed": dele if status == "via-base-codediff" else 0,
                     "added": add if status == "via-base-codediff" else 0,
                     "hunks": 0}
    return sorted(shared), only_ours, only_ref, rows


def subtree(rel: str) -> str:
    parts = rel.split("/")
    if len(parts) == 1:
        return parts[0]
    if parts[0] in ("maps",) and len(parts) > 1 and parts[1] == "createfx":
        return "maps/createfx"
    return "/".join(parts[:2])


def md_table(header: list[str], rows: list[list[object]]) -> str:
    out = ["| " + " | ".join(header) + " |", "|" + "|".join("---" for _ in header) + "|"]
    for row in rows:
        out.append("| " + " | ".join(str(c) for c in row) + " |")
    return "\n".join(out)


def main(argv: list[str]) -> int:
    args = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    args.add_argument("--ours-dir", default=DEFAULT_OURS)
    args.add_argument("--base-dir", default=DEFAULT_BASE)
    args.add_argument("--reference-dir", default=DEFAULT_REF)
    args.add_argument("--out-dir", default=DEFAULT_OUT)
    ns = args.parse_args(argv)

    ours = walk(ns.ours_dir)
    base = walk(ns.base_dir)
    ref = walk(ns.reference_dir)
    if not ref:
        print(f"reference not found: {ns.reference_dir}", file=sys.stderr)
        return 2
    live = dict(base)
    live.update(ours)  # overlay wins in the loader
    refs = scan_references(live)

    shared, only_ours, only_ref, rows = classify(ours, base, ref)

    # Reachability: a native-only path is referenced when a live script names it.
    for rel in only_ref:
        key = path_key(rel).lower()
        rows[rel]["referenced_by"] = refs.get(key, [])

    counts = collections.Counter(r["status"] for r in rows.values())

    per_tree: dict[str, collections.Counter] = collections.defaultdict(collections.Counter)
    for rel, row in rows.items():
        key = subtree(rel)
        per_tree[key]["total"] += 1
        per_tree[key][row["status"]] += 1
        if row["status"] == "via-base-codediff":
            pass  # counted separately; rows carry the deltas

    os.makedirs(ns.out_dir, exist_ok=True)
    with open(os.path.join(ns.out_dir, "rows.json"), "w", encoding="utf-8") as fh:
        json.dump({"ours_dir": ns.ours_dir, "base_dir": ns.base_dir,
                   "reference_dir": ns.reference_dir, "counts": dict(counts), "rows": rows},
                  fh, indent=1, sort_keys=True)

    lines = ["# Native script comparison", "",
             f"- ours: `{ns.ours_dir}` ({len(ours)} files)",
             f"- base: `{ns.base_dir}` ({len(base)} files)",
             f"- reference: `{ns.reference_dir}` ({len(ref)} files)", "",
             "## Totals", ""]
    order = ["identical", "crlf", "comment", "codediff", "only-ours",
             "via-base-identical", "via-base-crlf", "via-base-codediff", "missing"]
    lines.append(md_table(["status", "files"], [[k, counts.get(k, 0)] for k in order] +
                           [["shared", len(shared)], ["only-ours", len(only_ours)], ["only-reference", len(only_ref)]]))
    lines += ["", "## Per subtree", ""]
    tree_rows = []
    for key in sorted(per_tree):
        c = per_tree[key]
        tree_rows.append([key, c["total"], c.get("identical", 0) + c.get("crlf", 0) + c.get("comment", 0),
                          c.get("codediff", 0), c.get("only-ours", 0),
                          c.get("via-base-identical", 0) + c.get("via-base-crlf", 0) + c.get("via-base-codediff", 0),
                          c.get("missing", 0)])
    lines.append(md_table(["subtree", "paths", "same", "codediff", "only-ours", "via-base", "missing"], tree_rows))
    lines += ["", "## Code-differing files", "",
              md_table(["file", "ours", "ref", "-", "+", "hunks"],
                       [[rel, r["ours_lines"], r["ref_lines"], r["removed"], r["added"], r["hunks"]]
                        for rel, r in rows.items() if r["status"] == "codediff"]),
              "", "## Native-only paths with live references", ""]
    reach = [(rel, r["referenced_by"]) for rel, r in rows.items()
             if r["status"] in ("missing", "via-base-codediff", "via-base-identical", "via-base-crlf")
             and r.get("referenced_by")]
    lines.append(md_table(["file", "status", "referenced by"],
                          [[rel, rows[rel]["status"], ", ".join(refby)] for rel, refby in reach]) if reach else "_none_")
    with open(os.path.join(ns.out_dir, "report.md"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")

    print(json.dumps({"out_dir": ns.out_dir, "counts": dict(counts),
                      "shared": len(shared), "only_ours": len(only_ours),
                      "only_reference": len(only_ref),
                      "referenced_native_only": len(reach)}, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
