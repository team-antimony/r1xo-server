#!/usr/bin/env python3
"""Verify 3-tier script license provenance for r1xo-server.

SPDX-License-Identifier: AGPL-3.0-or-later

Classifies every file in Ember Forge's native-scripts.zip into:
  - Tier 1A: Explicit in-file `SPDX-License-Identifier: AGPL-3.0-or-later`
             (NonCommercial further restriction void under AGPLv3 s.7).
  - Tier 1B: Unmodified upstream 2697/sh1x script (in reference-scripts.zip /
             2697runtime/game/server2697/scripts), or <= 8-line forwarding stub,
             or 7-line retail createart fog/vision wrapper.
  - Tier 2:  Unheadered Ember-only file or unheadered Ember modifications on top
             of 2697. Copying verbatim or >=50% non-2697 line overlap is FORBIDDEN.

Exits 0 iff 0 Tier-2 violations and 100% Tier-1A SPDX retention.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_NAT_ZIP = Path(r"C:\Users\a\AppData\Local\Programs\EmberForge\managed\program\native\native-scripts.zip")
DEFAULT_2697_DIR = Path(r"D:\call-of-duty-files\2697runtime\game\server2697\scripts")


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    return text


def norm_code_lines(text: str) -> list[str]:
    clean = strip_comments(text.replace("\r\n", "\n").replace("\r", "\n"))
    out = []
    for ln in clean.splitlines():
        s = re.sub(r"\s+", " ", ln).strip()
        if s and s not in ("{", "}", "};"):
            out.append(s)
    return out


def is_trivial_stub_or_createart(rel: str, code_lines: list[str]) -> bool:
    if len(code_lines) <= 8:
        return True
    if rel.startswith("maps/createart/") and len(code_lines) <= 15:
        return True
    if rel.startswith("maps/mp/mp_") and len(code_lines) <= 15:
        return True
    return False


def has_agpl_spdx(text: str) -> bool:
    return "SPDX-License-Identifier: AGPL-3.0" in text or "AGPL-3.0-or-later" in text


def load_2697_scripts(root_2697: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if not root_2697.exists():
        return out
    for p in root_2697.rglob("*"):
        if p.is_file() and p.suffix.lower() in (".gsc", ".csc", ".atr", ".csv", ".txt"):
            rel = p.relative_to(root_2697).as_posix()
            out[rel] = p.read_text(encoding="utf-8", errors="replace")
    return out


def classify_native_zip(nat_zip: Path, ref_2697: dict[str, str]):
    tier1a: dict[str, str] = {}
    tier1b: dict[str, str] = {}
    tier2: dict[str, tuple[str, set[str]]] = {}  # rel -> (text, non_2697_code_lines)

    with zipfile.ZipFile(nat_zip) as zf:
        for name in sorted(zf.namelist()):
            if name.endswith("/"):
                continue
            rel = name[len("native-scripts/"):] if name.startswith("native-scripts/") else name
            if not rel.lower().endswith(".gsc"):
                continue
            txt = zf.read(name).decode("utf-8", errors="replace")
            cl = norm_code_lines(txt)
            stripped = rel.split("/", 1)[1] if "/" in rel else rel
            ref_key = next((c for c in (rel, "zm/" + stripped, stripped) if c in ref_2697), None)
            ref_lines = set(norm_code_lines(ref_2697[ref_key])) if ref_key else set()

            if has_agpl_spdx(txt):
                tier1a[rel] = txt
            elif (ref_key and norm_code_lines(ref_2697[ref_key]) == cl) or is_trivial_stub_or_createart(rel, cl):
                tier1b[rel] = txt
            else:
                non_ref = set(cl) - ref_lines
                tier2[rel] = (txt, non_ref)
    return tier1a, tier1b, tier2


KNOWN_LEGACY_TIER2 = frozenset({
    "maps/mp/equipment/_bouncingbetty.gsc",
    "maps/mp/gametypes/_deathicons.gsc",
    "maps/mp/gametypes/borg.gsc",
    "maps/mp/gametypes/cha.gsc",
    "zm/aitype/zombie_dog.gsc",
})


def main() -> int:
    ap = argparse.ArgumentParser(description="Verify 3-tier GSC provenance in r1xo-server.")
    ap.add_argument("--scripts-dir", type=Path, default=ROOT / "scripts" / "overlay319")
    ap.add_argument("--only", action="append", default=[], help="Restrict scan to relative prefixes (e.g. zhunt, zarena, survival, zm)")
    ap.add_argument("--native-zip", type=Path, default=DEFAULT_NAT_ZIP)
    ap.add_argument("--ref-2697", type=Path, default=DEFAULT_2697_DIR)
    ap.add_argument("--threshold", type=float, default=0.50)
    ap.add_argument("--json-out", type=Path, default=None)
    ap.add_argument("--skip-if-missing", action="store_true",
                    help="Exit 0 with SKIP notice when local native-scripts.zip is absent (CI runners)")
    ap.add_argument("--ratchet-known", action="store_true",
                    help="Fail on any missing SPDX or any Tier-2 violation outside the 5 tracked legacy backlog files")
    args = ap.parse_args()

    if not args.native_zip.exists():
        if args.skip_if_missing:
            print(f"SKIP: native-scripts.zip not found at {args.native_zip}")
            return 0
        print(f"ERROR: native-scripts.zip not found at {args.native_zip}", file=sys.stderr)
        return 2

    ref_2697 = load_2697_scripts(args.ref_2697)
    tier1a, tier1b, tier2 = classify_native_zip(args.native_zip, ref_2697)

    # Also build fast lookup for Tier 2 by path and basename
    tier2_by_rel = tier2
    tier1a_lines = {rel: set(norm_code_lines(txt)) for rel, txt in tier1a.items()}

    report = {
        "scanned": 0,
        "tier1a_adopted": [],
        "tier1a_missing_spdx": [],
        "tier1b_2697_or_stub": [],
        "tier2_violations": [],
        "independent_clean_room": 0,
    }

    for p in sorted(args.scripts_dir.rglob("*.gsc")):
        rel = p.relative_to(args.scripts_dir).as_posix()
        if args.only and not any(rel == pref or rel.startswith(pref.rstrip("/") + "/") for pref in args.only):
            continue
        report["scanned"] += 1
        txt = p.read_text(encoding="utf-8", errors="replace")
        cl = norm_code_lines(txt)

        if rel in tier1a:
            stripped = rel.split("/", 1)[1] if "/" in rel else rel
            ref_key = next((c for c in (rel, "zm/" + stripped, stripped) if c in ref_2697), None)
            ref_lines = set(norm_code_lines(ref_2697[ref_key])) if ref_key else set()
            t1_non_ref = set(tier1a_lines[rel]) - ref_lines
            ours_non_ref = set(cl) - ref_lines
            ov = (len(ours_non_ref & t1_non_ref) / max(1, len(ours_non_ref))) if ours_non_ref else 0.0
            if ov >= 0.40 and len(ours_non_ref) >= 8:
                if has_agpl_spdx(txt):
                    report["tier1a_adopted"].append({"path": rel, "overlap": round(ov, 3)})
                else:
                    report["tier1a_missing_spdx"].append({"path": rel, "overlap": round(ov, 3)})
                continue

        if rel in tier1b or is_trivial_stub_or_createart(rel, cl):
            report["tier1b_2697_or_stub"].append(rel)
            continue

        # Check Tier 2 violation at same path (or stripped path for survival/coop)
        candidates = [rel]
        if rel.startswith("coop/"):
            candidates.append("survival/" + rel[len("coop/"):])
        elif rel.startswith("survival/"):
            candidates.append("coop/" + rel[len("survival/"):])

        violated = False
        for cand in candidates:
            if cand in tier2_by_rel:
                t2_txt, t2_non_ref = tier2_by_rel[cand]
                # Exclude lines that come from 2697ref
                stripped = rel.split("/", 1)[1] if "/" in rel else rel
                ref_key = next((c for c in (rel, cand, "zm/" + stripped, stripped) if c in ref_2697), None)
                ref_lines = set(norm_code_lines(ref_2697[ref_key])) if ref_key else set()
                ours_non_ref = set(cl) - ref_lines
                if len(ours_non_ref) >= 10 and len(t2_non_ref) >= 10:
                    inter = len(ours_non_ref & t2_non_ref)
                    ratio = inter / max(1, min(len(ours_non_ref), len(t2_non_ref)))
                    if txt.replace("\r\n", "\n") == t2_txt.replace("\r\n", "\n") or ratio >= args.threshold:
                        report["tier2_violations"].append({
                            "path": rel,
                            "tier2_match": cand,
                            "non_2697_overlap": round(ratio, 3),
                            "matched_lines": inter,
                        })
                        violated = True
                        break
        if not violated:
            report["independent_clean_room"] += 1

    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(report, indent=2), encoding="utf-8")

    print(f"Scanned {report['scanned']} .gsc files under {args.scripts_dir}")
    print(f"  Tier 1A (AGPL-3.0-or-later adopted): {len(report['tier1a_adopted'])}")
    print(f"  Tier 1A missing SPDX header:         {len(report['tier1a_missing_spdx'])}")
    print(f"  Tier 1B (2697 upstream / stubs):     {len(report['tier1b_2697_or_stub'])}")
    print(f"  Independent clean-room / r1xo:       {report['independent_clean_room']}")
    print(f"  Tier 2 VIOLATIONS:                   {len(report['tier2_violations'])}")

    hard_tier2 = []
    for v in report["tier1a_missing_spdx"]:
        print(f"  FAIL [MISSING_SPDX] {v['path']} (overlap={v['overlap']})")
    for v in report["tier2_violations"]:
        if args.ratchet_known and v["path"] in KNOWN_LEGACY_TIER2:
            print(f"  WARN [KNOWN_BACKLOG] {v['path']} vs {v['tier2_match']} "
                  f"(non-2697 overlap={v['non_2697_overlap']}, matched={v['matched_lines']})")
        else:
            hard_tier2.append(v)
            print(f"  FAIL [TIER2_OVERLAP] {v['path']} vs {v['tier2_match']} "
                  f"(non-2697 overlap={v['non_2697_overlap']}, matched={v['matched_lines']})")

    return 1 if (hard_tier2 or report["tier1a_missing_spdx"]) else 0


if __name__ == "__main__":
    raise SystemExit(main())
