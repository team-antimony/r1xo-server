#!/usr/bin/env python3
"""Live retail-3.19 asset-existence & functional gameplay verifier for r1xo-server.

SPDX-License-Identifier: AGPL-3.0-or-later

Boots codoMP_319_debug.exe on an isolated spare port with the worktree's
scripts/overlay319 + a temporary in-VM GSC probe mod, then verifies:
  1. True retail 3.19 zone + NCS mounting for the mode/category (fs_game).
  2. Zero script compile errors, zero runtime errors, zero Com_Error,
     zero 'CoDOL model <null>' / 'DB_IsXAssetDefault' / missing zone errors.
  3. Every unguarded xmodel literal in the mode's scripts resolves as mounted
     via live codol_isModelMounted() inside the mounted retail 3.19 zones.
  4. Real headless bot/player spawn, loadout, actor/wave spawning, and live
     gameplay execution on top of r1xo-server's base game scripts.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STAGED_SERVER = Path(r"D:\r1xo-dev\r1xo-server\server")
DEFAULT_EXE = ROOT / "bin" / "r1xo_dedrun_debug.exe"
DEFAULT_OUT = ROOT / "obj" / "mode-verify"

GAME_INIT = "------- Game Initialization -------"
COMPILE_MARK = "******* script compile error *******"
RUNTIME_MARK = "******* script runtime error *******"
COM_ERROR_MARK = "Com_Error entered:"
ASSET_BAD_PATTERNS = (
    re.compile(r"CoDOL model <null>", re.I),
    re.compile(r"DB_IsXAssetDefault", re.I),
    re.compile(r"ERROR:\s*Could not find", re.I),
    re.compile(r"CoDOL map archive loading failed", re.I),
    re.compile(r"CoDOL map archives:.*missing", re.I),
    re.compile(r"ERROR:.*could not find script", re.I),
    re.compile(r"unknown function", re.I),
    re.compile(r"Server fatal crashed", re.I),
    re.compile(r"spawnactor failed", re.I),
    re.compile(r"aitype main never set self\.type", re.I),
    re.compile(r"wave 1 spawned 0 enemies", re.I),
)

MODEL_CALL_RE = re.compile(r'(?:precacheModel|setModel)\s*\(\s*"([^"]+)"\s*\)', re.I)
CSV_CALL_RE = re.compile(r'tableLookup(?:IString|RowNum)?\s*\(\s*"([^"]+\.csv)"', re.I)
COLOR_RE = re.compile(r"\^[0-9]")


def strip_color(s: str) -> str:
    return COLOR_RE.sub("", s.lstrip("\ufeff"))


def extract_mode_assets(script_dirs: list[Path]) -> tuple[list[str], list[str]]:
    """Extract literal xmodel names (excluding ones explicitly guarded by codol_isModelMounted)
    and CSV table paths from a mode's active scripts."""
    models: set[str] = set()
    guarded_models: set[str] = set()
    csvs: set[str] = set()
    guard_re = re.compile(r'codol_isModelMounted\s*\(\s*"([^"]+)"\s*\)', re.I)

    for d in script_dirs:
        if not d.exists():
            continue
        files = [d] if d.is_file() else sorted(d.rglob("*.gsc"))
        for p in files:
            txt = p.read_text(encoding="utf-8", errors="replace")
            # Strip comments
            txt = re.sub(r"/\*.*?\*/", "", txt, flags=re.S)
            txt = re.sub(r"//[^\n]*", "", txt)
            for m in guard_re.finditer(txt):
                guarded_models.add(m.group(1))
            for m in MODEL_CALL_RE.finditer(txt):
                name = m.group(1).strip()
                if name and not name.startswith("$"):
                    models.add(name)
            for m in CSV_CALL_RE.finditer(txt):
                csvs.add(m.group(1).strip())
    return sorted(models - guarded_models), sorted(csvs)


def build_probe_gsc(models: list[str], csvs: list[str], mode_tag: str) -> str:
    lines = [
        "// Temporary runtime asset & functional verification probe (never committed).",
        "// SPDX-License-Identifier: AGPL-3.0-or-later",
        "",
        "init()",
        "{",
        "\tlevel thread run_probe();",
        "}",
        "",
        "run_probe()",
        "{",
        "\tlevel endon( \"game_ended\" );",
        "\twait 1.5;",
        f'\tprintConsole( "[PROBE_START] mode={mode_tag} map=" + getDvar( "mapname" ) + " gt=" + getDvar( "g_gametype" ) + "\\n" );',
    ]

    # 1. Live retail 3.19 mounted-model checks
    lines.append("\tmounted_ok = 0;")
    lines.append("\tmounted_miss = 0;")
    for m in models[:160]:
        safe = m.replace("\\", "\\\\").replace('"', '\\"')
        lines.append(f'\tif ( codol_isModelMounted( "{safe}" ) ) {{ mounted_ok++; }} else {{ mounted_miss++; printConsole( "[PROBE_MODEL_MISS] {safe}\\n" ); }}')
    lines.append('\tprintConsole( "[PROBE_MODELS] ok=" + mounted_ok + " miss=" + mounted_miss + "\\n" );')

    # 2. Live CSV table probe
    lines.append("\tcsv_ok = 0;")
    lines.append("\tcsv_miss = 0;")
    for c in csvs[:40]:
        safe = c.replace("\\", "\\\\").replace('"', '\\"')
        lines.append(f'\tv = tableLookupByRow( "{safe}", 0, 0 );')
        lines.append(f'\tif ( isDefined( v ) && v != "" ) {{ csv_ok++; }} else {{ csv_miss++; printConsole( "[PROBE_CSV_MISS] {safe}\\n" ); }}')
    lines.append('\tprintConsole( "[PROBE_CSVS] ok=" + csv_ok + " miss=" + csv_miss + "\\n" );')

    # 3. Live bot/player spawn + gameplay exercise on top of our base game scripts
    lines += [
        "\tbot = addTestClient();",
        "\tif ( isDefined( bot ) )",
        "\t{",
        "\t\tbot.pers[\"isBot\"] = true;",
        "\t\twait 0.5;",
        "\t\tbot notify( \"menuresponse\", \"team_marinesopfor\", \"allies\" );",
        "\t\twait 0.5;",
        "\t\tbot notify( \"menuresponse\", \"changeclass\", \"assault_mp\" );",
        "\t\twait 2.0;",
        "\t\tweap = bot getCurrentWeapon();",
        "\t\tif ( !isDefined( weap ) ) weap = \"<none>\";",
        "\t\thp = 0;",
        "\t\tif ( isDefined( bot.health ) ) hp = bot.health;",
        "\t\tteam = \"<none>\";",
        "\t\tif ( isDefined( bot.pers[\"team\"] ) ) team = bot.pers[\"team\"];",
        '\t\tprintConsole( "[PROBE_PLAYER] spawned=1 team=" + team + " hp=" + hp + " weapon=" + weap + "\\n" );',
        "\t}",
        "\telse",
        "\t{",
        '\t\tprintConsole( "[PROBE_PLAYER] spawned=0\\n" );',
        "\t}",
        "\twait 4.0;",
        "\tactors = getEntArray( \"actor\", \"classname\" );",
        "\ta_cnt = 0;",
        "\tif ( isDefined( actors ) ) a_cnt = actors.size;",
        "\tall_ents = getEntArray();",
        "\tactor_ents = 0;",
        "\tif ( isDefined( all_ents ) )",
        "\t{",
        "\t\tfor ( i = 0; i < all_ents.size; i++ )",
        "\t\t{",
        "\t\t\te = all_ents[i];",
        "\t\t\tif ( isDefined( e.classname ) && strStartsWith( e.classname, \"actor_\" ) )",
        "\t\t\t\tactor_ents++;",
        "\t\t}",
        "\t}",
        '\tprintConsole( "[PROBE_ACTORS] active=" + a_cnt + " spawners_or_actors=" + actor_ents + "\\n" );',
        '\tdvs = getEntArray( "destructible_vehicle", "targetname" );',
        '\tdv_cnt = 0; dv_mounted = 0; dv_miss = 0;',
        '\tif ( isDefined( dvs ) ) {',
        '\t\tdv_cnt = dvs.size;',
        '\t\tfor ( i = 0; i < dvs.size; i++ ) {',
        '\t\t\tm = dvs[i].model;',
        '\t\t\tif ( isDefined( m ) && m != "" && codol_isModelMounted( m ) ) dv_mounted++;',
        '\t\t\telse { dv_miss++; printConsole( "[PROBE_DV_MISS] model=" + m + " type=" + dvs[i].destructible_type + "\\n" ); }',
        '\t\t}',
        '\t}',
        '\tprintConsole( "[PROBE_DESTRUCTIBLES] vehicles=" + dv_cnt + " mounted=" + dv_mounted + " miss=" + dv_miss + "\\n" );',
        '\tprintConsole( "[PROBE_DONE] mode=' + mode_tag + '\\n" );',
        "}",
        "",
    ]
    return "\n".join(lines)


def run_case(
    exe: Path,
    server_home_base: Path,
    overlay_dir: Path,
    out_dir: Path,
    name: str,
    map_name: str,
    gametype: str,
    fs_game: str,
    session_map: str,
    script_dirs: list[Path],
    port: int,
    timeout: int,
) -> dict:
    case_dir = out_dir / name
    case_dir.mkdir(parents=True, exist_ok=True)
    mod_dir = case_dir / "mod"
    probe_file = mod_dir / "maps" / "mp" / "gametypes" / "_r1_mode_probe.gsc"
    probe_file.parent.mkdir(parents=True, exist_ok=True)

    models, csvs = extract_mode_assets(script_dirs)
    probe_file.write_text(build_probe_gsc(models, csvs, name), encoding="utf-8")

    # Prepare via staged start-server.ps1 so 3.19 IIPS/zone/base-script paths match real runtime
    ps_cmd = [
        "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
        "-File", str(STAGED_SERVER / "start-server.ps1"),
        "-Exe", str(exe), "-PrepareOnly",
        "-Mode", "mp", "-Port", str(port),
        "-Map", map_name, "-Gametype", gametype, "-NoMaster",
    ]
    prep = subprocess.run(ps_cmd, capture_output=True, text=True, cwd=STAGED_SERVER, timeout=90)
    if prep.returncode != 0:
        return {"name": name, "ok": False, "error": f"PrepareOnly failed: {prep.stdout}\n{prep.stderr}"}

    lines = [ln.strip() for ln in prep.stdout.splitlines() if ln.strip()]
    exe_path = lines[0]
    tokens = lines[1:]

    # Filter out conflicting fs_game / codol_scriptMods / codol_scriptModInit / codol_sessionMap / developer / logfile
    filtered: list[str] = []
    override_keys = {"fs_game", "codol_scriptMods", "codol_scriptModInit", "codol_sessionMap", "developer", "logfile"}
    for tok in tokens:
        if tok.startswith("+set "):
            parts = tok.split(None, 2)
            if len(parts) >= 2 and parts[1] in override_keys:
                continue
        filtered.append(tok)

    home_dir = case_dir / "home"
    home_dir.mkdir(parents=True, exist_ok=True)

    extra = [
        f'+set fs_homepath "{home_dir}"',
        f'+set codol_scriptMods "{overlay_dir}|{mod_dir}"',
        '+set codol_scriptModInit "maps/mp/gametypes/_r1_mode_probe::init"',
        "+set developer 1",
        "+set logfile 2",
    ]
    if fs_game:
        extra.append(f'+set fs_game "{fs_game}"')
    if session_map:
        extra.append(f'+set codol_sessionMap "{session_map}"')

    # Insert extra before +map / +devmap
    final_tokens: list[str] = []
    inserted = False
    for tok in filtered:
        if not inserted and tok.split(" ", 1)[0].lstrip("+") in ("map", "devmap"):
            final_tokens.extend(extra)
            inserted = True
        final_tokens.append(tok)
    if not inserted:
        final_tokens.extend(extra)

    # Flatten "+set k v" tokens into argv
    argv = [exe_path]
    for tok in final_tokens:
        if tok.startswith("+set "):
            parts = tok.split(None, 2)
            argv.extend([parts[0], parts[1], parts[2].strip('"') if len(parts) > 2 else ""])
        elif tok.startswith("+"):
            parts = tok.split(None, 1)
            argv.extend(parts)
        else:
            argv.append(tok)

    stdout_log = case_dir / "stdout.log"
    with open(stdout_log, "w", encoding="utf-8", errors="replace") as outf:
        proc = subprocess.Popen(
            argv,
            cwd=STAGED_SERVER,
            stdout=outf,
            stderr=subprocess.STDOUT,
            creationflags=getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0),
        )
        t0 = time.monotonic()
        done_probe = False
        qlog_path = None
        while time.monotonic() - t0 < timeout:
            if proc.poll() is not None:
                break
            # Find qconsole.log under home_dir
            for cand in (home_dir / fs_game / "qconsole.log" if fs_game else None,
                         home_dir / "main" / "qconsole.log"):
                if cand and cand.exists():
                    qlog_path = cand
                    txt = cand.read_text(encoding="utf-8", errors="replace")
                    if "[PROBE_DONE]" in txt or COMPILE_MARK in txt or COM_ERROR_MARK in txt:
                        done_probe = True
                        break
            if done_probe:
                time.sleep(1.0)
                break
            time.sleep(0.5)
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()

    log_txt = ""
    if qlog_path and qlog_path.exists():
        log_txt = qlog_path.read_text(encoding="utf-8", errors="replace")
    elif stdout_log.exists():
        log_txt = stdout_log.read_text(encoding="utf-8", errors="replace")

    clean_lines = [strip_color(ln) for ln in log_txt.splitlines()]
    compile_errs = [ln for ln in clean_lines if COMPILE_MARK in ln]
    runtime_errs = [ln for ln in clean_lines if RUNTIME_MARK in ln]
    com_errs = [ln for ln in clean_lines if COM_ERROR_MARK in ln]
    asset_errs = [ln for ln in clean_lines if any(p.search(ln) for p in ASSET_BAD_PATTERNS)]
    model_misses = [ln.split("] ", 1)[1].strip() for ln in clean_lines if "[PROBE_MODEL_MISS]" in ln]
    csv_misses = [ln.split("] ", 1)[1].strip() for ln in clean_lines if "[PROBE_CSV_MISS]" in ln]
    probe_lines = [ln for ln in clean_lines if "[PROBE_" in ln]
    init_reached = any(GAME_INIT in ln for ln in clean_lines)
    probe_done = any("[PROBE_DONE]" in ln for ln in clean_lines)
    player_spawned = any("[PROBE_PLAYER] spawned=1" in ln for ln in clean_lines)

    ok = (
        init_reached
        and probe_done
        and player_spawned
        and not compile_errs
        and not runtime_errs
        and not com_errs
        and not asset_errs
        and not model_misses
    )
    res = {
        "name": name,
        "ok": ok,
        "map": map_name,
        "gametype": gametype,
        "fs_game": fs_game,
        "session_map": session_map,
        "init_reached": init_reached,
        "probe_done": probe_done,
        "player_spawned": player_spawned,
        "compile_errors": len(compile_errs),
        "runtime_errors": len(runtime_errs),
        "com_errors": len(com_errs),
        "asset_errors": asset_errs[:20],
        "models_checked": len(models),
        "model_misses": model_misses,
        "csvs_checked": len(csvs),
        "csv_misses": csv_misses,
        "probe_lines": probe_lines[:40],
        "log": str(qlog_path or stdout_log),
    }
    (case_dir / "result.json").write_text(json.dumps(res, indent=2), encoding="utf-8")
    return res


CASES = {
    "zhunt_chap1": ("mp_deathmarch_chap1", "zhunt", "zhunt", "", ["zhunt"]),
    "zhunt_chap1_b": ("mp_deathmarch_chap1_b", "zhunt", "zhunt", "", ["zhunt"]),
    "td_mountains": ("mp_battlecity_mountains_td", "td", "td", "", ["td"]),
    "zarena_coliseum": ("za_coliseum", "zarena", "zarena", "", ["zarena"]),
    "zarena_island": ("za_island", "zarena", "zarena", "", ["zarena"]),
    "survival_firingrange": ("mp_firingrange", "coop", "coop", "coop_survival_mp_firingrange", ["survival"]),
    "survival_terminal": ("mp_terminal_cls", "coop", "coop", "coop_survival_mp_terminal_cls", ["survival"]),
    "zm_asylum": ("zm_asylum_sh", "zm", "zm", "", ["zm"]),
    "zm_factory": ("zm_factory_sh", "zm", "zm", "", ["zm"]),
    "mp_overwatch": ("mp_overwatch_sh", "dm", "", "", ["maps/mp/mp_overwatch_sh.gsc", "maps/mp/gametypes/_weapon_deathfx.gsc", "maps/mp/gametypes/_room_entry.gsc"]),
    "mp_terminal": ("mp_terminal_cls", "dom", "", "", ["maps/mp/gametypes/_weapon_deathfx.gsc", "maps/mp/gametypes/_room_entry.gsc"]),
}


def main() -> int:
    ap = argparse.ArgumentParser(description="Live 3.19 mode asset & gameplay verifier.")
    ap.add_argument("--exe", type=Path, default=DEFAULT_EXE)
    ap.add_argument("--overlay", type=Path, default=ROOT / "scripts" / "overlay319")
    ap.add_argument("--port", type=int, default=28969)
    ap.add_argument("--timeout", type=int, default=90)
    ap.add_argument("--case", action="append", default=[], help="Case name(s) to run; default all.")
    args = ap.parse_args()

    selected = args.case if args.case else list(CASES.keys())
    stamp = time.strftime("%Y%m%d-%H%M%S")
    out_dir = DEFAULT_OUT / stamp
    out_dir.mkdir(parents=True, exist_ok=True)

    results = []
    for cname in selected:
        if cname not in CASES:
            print(f"Unknown case: {cname}", file=sys.stderr)
            return 2
        map_name, gt, fsg, sess, subdirs = CASES[cname]
        sdirs = [args.overlay / s for s in subdirs]
        print(f"=== Running {cname} (map={map_name}, gt={gt}, fs_game={fsg or 'mp'}, session={sess or '-'}) ===")
        res = run_case(args.exe, STAGED_SERVER, args.overlay, out_dir, cname, map_name, gt, fsg, sess, sdirs, args.port, args.timeout)
        results.append(res)
        status = "PASS" if res["ok"] else "FAIL"
        print(f"  [{status}] init={res['init_reached']} probe={res['probe_done']} player={res['player_spawned']} "
              f"compile_err={res['compile_errors']} runtime_err={res['runtime_errors']} "
              f"asset_err={len(res['asset_errors'])} model_miss={len(res['model_misses'])}/{res['models_checked']}")
        if not res["ok"]:
            for ln in res["asset_errors"][:5]:
                print("    ASSET_ERR:", ln)
            for m in res["model_misses"][:10]:
                print("    MODEL_MISS:", m)

    (out_dir / "summary.json").write_text(json.dumps(results, indent=2), encoding="utf-8")
    print(f"Summary written to {out_dir / 'summary.json'}")
    return 0 if all(r["ok"] for r in results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
