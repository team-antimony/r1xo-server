"""Boot every zm_* and coop_survival_* map in the 3.19 data set and classify it.

Each map gets its own spare loopback UDP port, its own server home (the
``fs_homepath`` derived from that port), and the debug server build. The
harness waits for ``------- Game Initialization -------``, lets the map's
scripts run for ``--settle`` seconds, then reads the log for:

  * script compile errors (and the file:line that failed to compile),
  * script runtime errors (and the file:line that raised),
  * ``Com_Error`` entries and the fatal reason,
  * the inherited constant-configstring bank row count,
  * the mounted native map-zone count.

The candidate list comes from the 3.19 IIPS index and the extracted zone
cache, so a map can only be absent if every source of zones says it is
absent. ``report.md`` and ``results.json`` are written under
``obj/category-matrix/<stamp>`` and every row names its qconsole log. A map
that cannot be prepared, never reaches Game Initialization, or fails the
checks is a FAIL row; the harness never drops a candidate silently.

This writes only under ``obj/`` and the server's own ``data/home/`` tree.
It does not edit ``src/``, ``scripts/`` or the 319ref tables.

Usage:
    python tests/test_codol_category_matrix.py --allow-running
    python tests/test_codol_category_matrix.py --only zm_asylum_sh
    python tests/test_codol_category_matrix.py --settle 20 --timeout 180
"""

import argparse
import json
import os
import re
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_EXE = ROOT / "bin" / "r1xo_dedrun_debug.exe"
DEFAULT_INDEX = ROOT / "data" / "cache" / "zones" / "_ifs_index.tsv"
DEFAULT_CACHE = ROOT / "data" / "cache" / "zones"
DEFAULT_OUT = ROOT / "obj" / "category-matrix"

GAME_INIT = "------- Game Initialization -------"
COMPILE_MARK = "******* script compile error *******"
RUNTIME_MARK = "******* script runtime error *******"
COM_ERROR_MARK = "Com_Error entered:"
FATAL_MARKS = (
    COMPILE_MARK,
    RUNTIME_MARK,
    COM_ERROR_MARK,
    "Server fatal crashed",
    "CoDOL map archive loading failed",
    "CoDOL inherited configstring initialization failed",
    "ERROR: Could not find zone",
)
COLOR = re.compile(r"\^[0-9]")
FILE_LINE = re.compile(r"\(file '([^']+)', line (\d+)\)")
INHERITED = re.compile(r"CoDOL inherited configstrings installed:\s*(\d+)\s*\(([^)]*)\)")
INHERITED_SYNTH = re.compile(r"CoDOL inherited configstrings synthesized from 3\.19 NCS \(([^)]*)\)")
MOUNTED = re.compile(r"CoDOL native map archives mounted:\s*(\d+)\s*\(([^)]*)\)")
STARTUP_MOUNTED = re.compile(r"CoDOL native startup archives mounted:\s*(\d+)")
IIPS_ZONES = re.compile(r"3\.19 IIPS cache: loaded index \((\d+) zones across (\d+) ff_\*\.ifs archives\)")
SURVIVAL_ZONE_MISSING = re.compile(r"is missing from the 3\.19 zones")


def unused_udp_port():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def strip_color(line):
    return COLOR.sub("", line.lstrip("\ufeff"))


def refuse_parallel_game(allow_running):
    """Do not start a second game process beside a live client/server by default."""
    if allow_running:
        return
    result = subprocess.run(["tasklist", "/FO", "CSV", "/NH"], capture_output=True,
                            text=True, check=True)
    names = {line.split(",", 1)[0].strip('"').lower()
             for line in result.stdout.splitlines() if line.strip()}
    active = sorted(name for name in names
                    if name in ("c1.exe", "codomp_client_shipretail.exe")
                    or name.startswith("codomp_319"))
    if active:
        raise SystemExit("refusing to boot beside a running client/server: "
                         + ", ".join(active) + " (pass --allow-running)")


def discover_maps(index_path, cache_dir):
    """Every base map zone in the 3.19 IIPS index or extracted cache.

    The const/load/localized companion zones and ``_addon_``/``_load``
    variants are not maps. The result is deterministic and complete.
    """
    names = set()
    if index_path.exists():
        for line in index_path.read_text(encoding="utf-8", errors="replace").splitlines():
            if not line or line.startswith("#"):
                continue
            names.add(Path(line.split("\t", 1)[0]).stem)
    if cache_dir.exists():
        names.update(path.stem for path in cache_dir.glob("*.ff"))
    variants = re.compile(r"_(const|load|localized)$")
    zm = sorted(name for name in names
                if name.startswith("zm_") and not variants.search(name)
                and ".ff" not in name)
    coop = sorted(name for name in names
                  if name.startswith("coop_survival_") and not variants.search(name)
                  and ".ff" not in name)
    maps = [("zm", name) for name in zm] + [("coop_survival", name) for name in coop]
    if not maps:
        raise SystemExit(f"no zm_*/coop_survival_* zones found in {index_path} or {cache_dir}")
    return maps


def prepare(server_root, exe, mode, port, map_name, gametype):
    """Ask start-server.ps1 for the exact exe and argument tokens."""
    if mode not in ("mp", "private"):
        mode = "mp"
    command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
               "-File", str(server_root / "start-server.ps1"),
               "-Exe", str(exe), "-PrepareOnly",
               "-Mode", mode, "-Port", str(port), "-Map", map_name,
               "-Gametype", gametype, "-NoMaster"]
    done = subprocess.run(command, capture_output=True, text=True,
                          cwd=server_root, timeout=90)
    if done.returncode != 0:
        raise RuntimeError("start-server.ps1 -PrepareOnly failed:\n"
                           + done.stdout + done.stderr)
    lines = [line.strip() for line in done.stdout.splitlines() if line.strip()]
    if len(lines) < 2:
        raise RuntimeError("unexpected PrepareOnly output:\n" + done.stdout)
    exe_path = lines[0]
    tokens = lines[1:]
    if not any(token.split(" ", 1)[0].lstrip("+") in ("map", "devmap")
               for token in tokens):
        raise RuntimeError("PrepareOnly produced no map command:\n" + done.stdout)
    return exe_path, tokens


def arg_value(tokens, name, default=""):
    for token in tokens:
        if token.startswith("+set "):
            parts = token.split(None, 2)
            if len(parts) == 3 and parts[1] == name:
                return parts[2].strip('"')
    return default


def insert_before_map(tokens, extra):
    """Put the harness cvars before the map command so they win over the cfg."""
    for index, token in enumerate(tokens):
        if token.split(" ", 1)[0].lstrip("+") in ("map", "devmap"):
            return tokens[:index] + extra + tokens[index:]
    return tokens + extra


def read_growth(path, position):
    """Read only bytes appended since ``position``; never re-read the log."""
    try:
        with path.open("rb") as handle:
            handle.seek(position)
            data = handle.read()
    except OSError:
        return "", position
    return data.decode("utf-8", errors="replace"), position + len(data)


def force_kill(process):
    """The debug build can ignore a graceful quit after a fatal path."""
    if process.poll() is not None:
        return
    subprocess.run(["taskkill", "/F", "/T", "/PID", str(process.pid)],
                   capture_output=True, check=False)
    try:
        process.kill()
    except OSError:
        pass


def collect_failure_details(text, marker, limit=8):
    """The file:line/message that follows each marker."""
    entries = []
    lines = [strip_color(line) for line in text.splitlines()]
    for index, line in enumerate(lines):
        if marker not in line:
            continue
        detail = ""
        message = ""
        for follow in lines[index + 1:index + 1 + limit]:
            follow = follow.strip()
            if not follow:
                continue
            if FILE_LINE.search(follow):
                detail = follow
                message = follow.split(" (file ", 1)[0].strip()
                break
        entries.append({"detail": detail or "<no detail>", "message": message or detail or "<no detail>"})
    return entries


def collect_com_error_reasons(text):
    lines = [strip_color(line) for line in text.splitlines()]
    reasons = []
    for index, line in enumerate(lines):
        if "With the reason:" in line:
            block = [line.strip()]
            for follow in lines[index + 1:index + 12]:
                follow = follow.strip()
                if (not follow or follow.startswith(("==== ", "----", "With the reason:"))
                        or follow.startswith(("CoDOL match report", "Script variables",
                                              "Hitch warning", "Frame time"))):
                    if len(block) > 1:
                        break
                    continue
                block.append(follow)
                if len(block) >= 5:
                    break
            reasons.append(" / ".join(block))
    return reasons


def analyse(text):
    inherited = INHERITED.findall(text)
    inherited_synth = INHERITED_SYNTH.findall(text)
    mounted = MOUNTED.findall(text)
    startup = STARTUP_MOUNTED.findall(text)
    iips = IIPS_ZONES.findall(text)

    compile_errors = collect_failure_details(text, COMPILE_MARK)
    runtime_errors = collect_failure_details(text, RUNTIME_MARK)
    com_errors = text.count(COM_ERROR_MARK)
    reasons = collect_com_error_reasons(text)

    missing_survival = sorted(set(re.findall(
        r"CoDOL map archives: 3\.19 gametype zone (\S+) is missing", text)))
    missing_zone = sorted(set(re.findall(r"ERROR: Could not find zone '([^']+)'", text)))
    missing_scripts = sorted(set(re.findall(r"Could not find script: (\S+)", text)))
    missing_rawfiles = sorted(set(re.findall(r'Could not load rawfile "([^"]+)"', text)))
    gametype_fallbacks = re.findall(
        r"The gametype (\S+) is not available! Will load gametype (\S+)", text)
    missing_assets = sorted(set(re.findall(
        r"CoDOL asset (\S+) has unresolved or invalid data", text)))
    bad_models = sorted(set(re.findall(
        r"CoDOL model (\S+) has invalid or unsupported native dependencies", text)))

    return {
        "game_initialization": GAME_INIT in text,
        "compile_errors": len(compile_errors),
        "compile_details": compile_errors[:6],
        "runtime_errors": len(runtime_errors),
        "runtime_details": runtime_errors[:6],
        "com_errors": com_errors,
        "com_error_reasons": reasons[:3],
        "inherited_bank_rows": int(inherited[-1][0]) if inherited else (0 if inherited_synth else None),
        "inherited_bank_category": inherited[-1][1] if inherited else (inherited_synth[-1] if inherited_synth else None),
        "mounted_zones": int(mounted[-1][0]) if mounted else None,
        "mounted_zone_detail": mounted[-1][1] if mounted else None,
        "startup_zones": int(startup[-1]) if startup else None,
        "iips_zones": int(iips[-1][0]) if iips else None,
        "iips_archives": int(iips[-1][1]) if iips else None,
        "missing_zones": sorted(set(missing_survival + missing_zone)),
        "missing_scripts": missing_scripts,
        "missing_rawfiles": missing_rawfiles,
        "gametype_fallbacks": gametype_fallbacks,
        "missing_assets": missing_assets,
        "bad_models": bad_models,
    }


def first_failure(metrics, reached, exited_early, exit_code, timeout, hung=False):
    """A single human-readable reason, preferring the exact script/table."""
    if metrics["compile_errors"]:
        detail = metrics["compile_details"][0]
        return f"script compile error: {detail['detail']} ({detail['message']})"
    if metrics["runtime_errors"]:
        detail = metrics["runtime_details"][0]
        return f"script runtime error: {detail['detail']} ({detail['message']})"
    if metrics["com_errors"]:
        reason = metrics["com_error_reasons"][0] if metrics["com_error_reasons"] else "<no reason>"
        extra = ""
        if metrics["missing_scripts"]:
            extra = "; missing script " + ", ".join(metrics["missing_scripts"])
        elif metrics["missing_assets"]:
            extra = "; missing table " + ", ".join(metrics["missing_assets"])
        elif metrics["bad_models"]:
            extra = "; missing model " + ", ".join(metrics["bad_models"])
        return f"Com_Error: {reason}{extra}"
    if metrics["missing_scripts"]:
        fallback = ""
        if metrics["gametype_fallbacks"]:
            fallback = (f" (gametype {metrics['gametype_fallbacks'][0][0]} fell back to "
                        f"{metrics['gametype_fallbacks'][0][1]})")
        return "missing script: " + ", ".join(metrics["missing_scripts"]) + fallback
    if metrics["missing_assets"]:
        return "missing table: " + ", ".join(metrics["missing_assets"])
    if metrics["bad_models"]:
        return "missing model dependency: " + ", ".join(metrics["bad_models"])
    if metrics["missing_zones"]:
        return "missing zone/table: " + ", ".join(metrics["missing_zones"])
    if not reached:
        return f"no Game Initialization within {timeout}s"
    if hung:
        return "watchdog killed the server after Game Initialization did not settle"
    if exited_early:
        return f"server exited with code {exit_code} before settle completed"
    if metrics["inherited_bank_rows"] is None:
        return "inherited configstrings were never installed (no bank row count)"
    if metrics["mounted_zones"] is None:
        return "no native map-zone mount count"
    if metrics["mounted_zones"] == 0:
        return "map archives mounted: 0"
    return ""


def run_map(server_root, exe, category, map_name, out_dir, settle, timeout, dry_run,
            native_overlay=None):
    if category == "zm":
        mode, gametype = "mp", "zm"
    else:
        mode, gametype = "mp", "survival"

    port = unused_udp_port()
    row = {
        "map": map_name,
        "category": category,
        "mode": mode,
        "gametype": gametype,
        "port": port,
    }
    try:
        exe_path, tokens = prepare(server_root, exe, mode, port, map_name, gametype)
    except Exception as error:  # prepare failure is a row, never a skipped map
        row.update({"status": "FAIL", "failure": f"prepare failed: {error}",
                    "log": None})
        return row

    # These override/confirm start-server's own values and make the log
    # deterministic. The args are appended after the prepared list so they win
    # over the cfg that start-server execs.
    extra = ["+set", "logfile", "2",
             "+set", "developer", "0",
             "+set", "developer_script", "0",
             "+set", "codol_scriptErrorsFatal", "0"]
    if native_overlay:
        extra += ["+set", "codol_scriptNativeOverlay", str(native_overlay)]
    tokens = insert_before_map(tokens, extra)
    command = f'"{exe_path}" ' + " ".join(tokens)
    password = arg_value(tokens, "rcon_password", "r1modlocal")
    home = Path(arg_value(tokens, "fs_homepath", ""))
    log = home / "main" / "qconsole.log"
    row.update({"log": str(log), "command": command})
    if dry_run:
        row.update({"status": "DRY", "failure": "", "metrics": analyse("")})
        return row

    log.parent.mkdir(parents=True, exist_ok=True)
    position = log.stat().st_size if log.exists() else 0
    out_dir.mkdir(parents=True, exist_ok=True)
    stdout = (out_dir / f"{map_name}.stdout").open("wb")
    stderr = (out_dir / f"{map_name}.stderr").open("wb")
    env = dict(os.environ, CODOL_NO_ERROR_BOX="1")
    process = subprocess.Popen(command, cwd=Path(exe_path).parent,
                               stdin=subprocess.DEVNULL, stdout=stdout,
                               stderr=stderr, env=env,
                               creationflags=subprocess.CREATE_NO_WINDOW)
    started = time.monotonic()
    # The debug build can sit in a startup path for minutes (or open an error
    # box despite CODOL_NO_ERROR_BOX). Never let one map block the matrix.
    hard_deadline = started + timeout + settle + 30
    timed_out = threading.Event()

    def watchdog():
        if process.poll() is None:
            timed_out.set()
            force_kill(process)

    timer = threading.Timer(max(1.0, hard_deadline - time.monotonic()), watchdog)
    timer.daemon = True
    timer.start()

    init_at = None
    text_parts = []
    exited_early = False
    hung = False
    try:
        while True:
            chunk, position = read_growth(log, position)
            if chunk:
                text_parts.append(chunk)
            cleaned = "\n".join(strip_color(line) for line in chunk.splitlines())
            if init_at is None and GAME_INIT in cleaned:
                init_at = time.monotonic()
            if any(mark in cleaned for mark in FATAL_MARKS):
                # A fatal path writes its reason and shuts down; give the
                # shutdown a moment to flush the reason lines.
                time.sleep(0.75)
                chunk, position = read_growth(log, position)
                if chunk:
                    text_parts.append(chunk)
                break
            code = process.poll()
            if code is not None:
                exited_early = init_at is not None
                break
            now = time.monotonic()
            if init_at is not None and now - init_at >= settle:
                break
            if timed_out.is_set() or now >= hard_deadline:
                hung = True
                break
            if now - started >= timeout:
                hung = init_at is not None
                break
            time.sleep(0.25)
    finally:
        timer.cancel()
        if process.poll() is None:
            # Clean shutdown through rcon, then force-kill. terminate() can be
            # ignored by a debug-build modal path, so taskkill /F is the backstop.
            message = (b"\xff\xff\xff\xffrcon \"" + password.encode("ascii")
                       + b"\" quit")
            try:
                with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
                    sock.settimeout(0.5)
                    sock.sendto(message, ("127.0.0.1", port))
            except OSError:
                pass
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                force_kill(process)
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    pass
        stdout.close()
        stderr.close()

    text = "".join(text_parts)
    if log.exists():
        chunk, position = read_growth(log, position)
        text += chunk
    metrics = analyse(text)
    reached = metrics["game_initialization"]
    exit_code = process.returncode
    failure = first_failure(metrics, reached, exited_early, exit_code, timeout, hung)
    row.update({
        "status": "PASS" if not failure else "FAIL",
        "failure": failure,
        "exit_code": exit_code,
        "reached_game_initialization": reached,
        "metrics": metrics,
    })
    return row


def write_report(out_dir, rows, args, discovered):
    results = {"generated": time.strftime("%Y-%m-%dT%H:%M:%S"),
               "exe": str(args.exe), "server_root": str(args.server_root),
               "discovered_maps": [name for _, name in discovered],
               "rows": rows}
    (out_dir / "results.json").write_text(json.dumps(results, indent=2) + "\n",
                                          encoding="utf-8")
    passed = sum(1 for row in rows if row["status"] == "PASS")
    failed = [row for row in rows if row["status"] != "PASS"]
    lines = [
        "# 3.19 category smoke matrix",
        "",
        f"Debug exe: `{args.exe}`",
        "",
        f"Result: **{passed}/{len(rows)} PASS**, {len(failed)} FAIL",
        "",
        "| map | mode/gametype | status | init | compile | runtime | Com_Error | missing script/table | inherited bank | mounted zones | log |",
        "|---|---|---|---|---|---|---|---|---|---|---|",
    ]
    for row in rows:
        metrics = row.get("metrics") or {}
        init = "yes" if row.get("reached_game_initialization") else "no"
        lines.append(
            f"| `{row['map']}` | {row.get('mode', '?')}/{row.get('gametype', '?')} "
            f"| **{row['status']}** | {init} | {metrics.get('compile_errors', '-')} "
            f"| {metrics.get('runtime_errors', '-')} | {metrics.get('com_errors', '-')} "
            f"| {', '.join((metrics.get('missing_scripts') or []) + (metrics.get('missing_assets') or []) + (metrics.get('bad_models') or [])) or '-'} "
            f"| {metrics.get('inherited_bank_rows') if metrics.get('inherited_bank_rows') is not None else '-'} "
            f"| {metrics.get('mounted_zones') if metrics.get('mounted_zones') is not None else '-'} "
            f"| `{row.get('log') or '-'}` |")
    if failed:
        lines += ["", "## Failures", ""]
        for row in failed:
            lines.append(f"- `{row['map']}` ({row.get('mode', '?')}/{row.get('gametype', '?')}): "
                         f"{row.get('failure') or row['status']}  ")
            lines.append(f"  log: `{row.get('log') or '-'}`")
    notes = [row for row in rows if row.get("status") == "PASS"
             and (row.get("metrics") or {}).get("runtime_errors") == 0
             and (row.get("metrics") or {}).get("compile_errors") == 0]
    if notes:
        lines += ["", "## Passed logs", ""]
        lines += [f"- `{row['map']}`: `{row['log']}`" for row in notes]
    lines += ["", "## Coverage", "",
              f"Discovered {len(discovered)} maps from the 3.19 IIPS index and zone cache. "
              f"Every discovered map has a row above; none were skipped."]
    (out_dir / "report.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return passed, failed


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--server-root", type=Path, default=ROOT)
    parser.add_argument("--exe", type=Path, default=DEFAULT_EXE)
    parser.add_argument("--index", type=Path, default=DEFAULT_INDEX)
    parser.add_argument("--cache", type=Path, default=DEFAULT_CACHE)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--settle", type=int, default=12,
                        help="seconds after Game Initialization to let map scripts run")
    parser.add_argument("--timeout", type=int, default=150,
                        help="seconds to reach Game Initialization")
    parser.add_argument("--retries", type=int, default=1,
                        help="retry a map once when it never opened a log/reached init")
    parser.add_argument("--only", action="append", default=[],
                        help="run only this base map name (repeatable)")
    parser.add_argument("--allow-running", action="store_true",
                        help="boot even while a client or another server is running")
    parser.add_argument("--native-overlay", type=Path, default=None,
                        help="optional codol_scriptNativeOverlay override path")
    parser.add_argument("--dry-run", action="store_true",
                        help="prepare and print the command lines without booting")
    args = parser.parse_args()
    if args.native_overlay is not None:
        args.native_overlay = args.native_overlay.resolve()

    args.server_root = args.server_root.resolve()
    args.exe = args.exe.resolve()
    for required in (args.exe, args.server_root / "start-server.ps1"):
        if not required.exists():
            raise SystemExit(f"missing: {required}")
    refuse_parallel_game(args.allow_running)

    discovered = discover_maps(args.index, args.cache)
    if args.only:
        wanted = set(args.only)
        missing = wanted - {name for _, name in discovered}
        if missing:
            raise SystemExit("unknown map(s): " + ", ".join(sorted(missing)))
        discovered = [(category, name) for category, name in discovered if name in wanted]

    stamp = time.strftime("%Y%m%d-%H%M%S")
    out_dir = args.out / stamp
    out_dir.mkdir(parents=True, exist_ok=True)
    rows = []
    for index, (category, map_name) in enumerate(discovered, 1):
        print(f"[{index}/{len(discovered)}] {category}: {map_name}", flush=True)
        row = run_map(args.server_root, args.exe, category, map_name, out_dir,
                      args.settle, args.timeout, args.dry_run, args.native_overlay)
        if (not args.dry_run and args.retries > 0 and row["status"] == "FAIL"
                and (row.get("failure") or "").startswith("no Game Initialization")
                and not (row.get("metrics") or {}).get("compile_errors")
                and not (row.get("metrics") or {}).get("runtime_errors")
                and not (row.get("metrics") or {}).get("com_errors")):
            print(f"    retrying {map_name}: {row['failure']}", flush=True)
            retry = run_map(args.server_root, args.exe, category, map_name, out_dir,
                            args.settle, args.timeout, args.dry_run, args.native_overlay)
            retry["retried_after"] = row.get("log")
            row = retry
        rows.append(row)
        metrics = row.get("metrics") or {}
        print(f"    {row['status']}: {row.get('failure') or 'reached Game Initialization'} "
              f"(bank={metrics.get('inherited_bank_rows')}, "
              f"zones={metrics.get('mounted_zones')}, port={row.get('port')})",
              flush=True)

    passed, failed = write_report(out_dir, rows, args, discovered)
    print(f"\nreport: {out_dir / 'report.md'}")
    print(f"PASS {passed}/{len(rows)}")
    if failed:
        print("FAIL:")
        for row in failed:
            print(f"  {row['map']}: {row.get('failure') or row['status']}")
            print(f"    log: {row.get('log')}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
