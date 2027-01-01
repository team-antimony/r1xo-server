"""Spec-compliance QA capture for the 3.19 debug server.

Boots ``codoMP_319_debug.exe`` on a spare loopback port with combat bots,
records the movement / mantle / animation / killstreak trace output plus the
engine spec tracker, then checks the invariants the retail 3.19 build
guarantees. Writes ``report.md``/``metrics.json`` under ``obj/spec-qa/<stamp>``
and exits non-zero when a hard invariant fails. The killstreak dispatcher runs
in a second, developer-1 boot because its test hook is developer-gated.

Why production script semantics by default (``--developer 0``):
  the GSC compiler only honours ``/# ... #/`` as disabled developer code in a
  non-developer compile ("normal script cannot reference a function in a
  /# ... #/ comment", ``_scr_compiler.asm``). ``_teams.gsc`` keeps its
  per-frame ``getPlayerData`` assertion loop inside such a block; with
  ``developer 1`` that loop becomes live code and floods the log with one
  runtime error per bot per frame. ``START-DEBUG-SERVER.ps1`` forces
  ``developer 1``, so a debug session captured through it cannot be used for
  script-semantics QA. ``--developer 1`` is kept for bisecting a C-side bug.

Only the C traces are enabled here (``codol_debugTrace 2`` and the
``codol_319Trace*`` family); the script-side ``codolPrintLn`` markers are
only used for the killstreak/bot probes.

Usage:
    python tests/test_codol_spec_qa.py
    python tests/test_codol_spec_qa.py --endgame --seconds 60 --bots 4
    python tests/test_codol_spec_qa.py --developer 1 --keep
"""

import argparse
import json
import os
import re
import secrets
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_codol_demo import DemoError, parse_demo  # noqa: E402
DEV = ROOT.parent.parent  # D:\r1xo-dev

# Runtime that owns start-server.ps1 and the unified data tree (base, scripts,
# overlays, home). The exe is the one just built here: start-server.ps1 emits
# absolute fs_basepath/fs_homepath for an exe outside its own bin\, so the
# instrumented worktree build runs against the staged data without a sync.
DEFAULT_SERVER_ROOT = DEV / "r1xo-server" / "server"
DEFAULT_EXE = ROOT / "bin" / "r1xo_dedrun_debug.exe"

# Lines that are expected in a bot match and are not spec divergence. The
# secure-profile line is unreachable with --developer 0; it is listed so a
# --developer 1 comparison reports it as waived instead of as a failure.
WAIVED_ERRORS = (
    "getPlayerData: cannot read persistent data",
)

HARD_FAILURE_KEYS = ("script_errors", "spec_violations", "pmove_fallbacks",
                     "mantle_imbalance", "mantle_strand")

MANTLE_START = re.compile(
    r"CoDOL C1 mantle start: client (\d+) time (-?\d+) total (\d+) trans (\d+) "
    r"flags (0x[0-9a-f]+) rise (-?[\d.]+) origin \((-?[\d.]+) (-?[\d.]+) (-?[\d.]+)\) "
    r"end \((-?[\d.]+) (-?[\d.]+) (-?[\d.]+)\) weapon (\d+) state (\d+) "
    r"anim (0x[0-9a-f]+) eF (0x[0-9a-f]+)")
MANTLE_END = re.compile(
    r"CoDOL C1 mantle end: client (\d+) time (-?\d+) total (\d+) trans (\d+) "
    r"flags (0x[0-9a-f]+) origin \((-?[\d.]+) (-?[\d.]+) (-?[\d.]+)\) "
    r"weapon (\d+) state (\d+) anim (0x[0-9a-f]+) eF (0x[0-9a-f]+) weapFlags (0x[0-9a-f]+)")
FALLBACK = re.compile(
    r"CoDOL pmerr fallback: client (\d+)(?: bot (\d+))? time (-?\d+) reason (\d+)")
PEMR = re.compile(r"CoDOL pmerr: c(\d+) .*? ang \((-?[\d.]+) (-?[\d.]+) (-?[\d.]+)\)")
PEMR_SUM = re.compile(r"CoDOL pmerr sum: c(\d+) diverged (\d+)/(\d+)")
ROV = re.compile(r"CoDOL rov: client (\d+) .*?toofar (\d+)")
ANIM = re.compile(r"CoDOL action anims: client (\d+)")
ANIM_MANTLE = re.compile(r"CoDOL action anims: client (\d+) mantle flags (0x[0-9a-f]+) "
                         r"timer (-?\d+) trans (\d+) -> (\S+)")
SPEC = re.compile(r"\[SPEC:([A-Z]+)\] (\S+):(\d+): (.*)")
SCRIPT_ERROR = re.compile(r"^\*{3,} script runtime error \*{3,}\s*$")
SCRIPT_ERROR_LINE = re.compile(r"^(.+?): \(file '(.+?)', line (\d+)\)\s*$")
UAV_ARITY = re.compile(r"too many parameters: \(file '(maps/mp/killstreaks/[^']+)'")
STREAK = re.compile(
    r"^CoDOL streak: ev=(\S+) client=(\d+) name=(\S+) .*? \| (.*)$")
LOG_PREFIX = re.compile(
    r"^\[\d{2}:\d{2}:\d{2}\.\d{3}\] \[[A-Z ]+\] \[[^\]]+\] (?:Error:\s*)?")
LOG_TIMESTAMP = re.compile(r"^\[(\d{2}):(\d{2}):(\d{2})\.(\d{3})\]")
TICK_DETAIL = re.compile(r"work=(\d+)\s+us\s+\(game=(\d+)\s+us,\s+send=(\d+)\s+us,\s+steps=(\d+)\)")
INITIAL_SPAWN_WINDOW_S = 3.0


def parse_log_ts(line):
    match = LOG_TIMESTAMP.match(line.lstrip("\ufeff"))
    if not match:
        return None
    h, m, s, ms = (int(match.group(i)) for i in range(1, 5))
    return ((h * 3600 + m * 60 + s) * 1000 + ms) / 1000.0


def parse_tick_entry(match):
    detail = match.group(4)
    entry = {
        "category": match.group(1),
        "file": match.group(2),
        "line": int(match.group(3)),
        "detail": detail[:180],
    }
    tick = TICK_DETAIL.search(detail)
    if tick:
        work_us = int(tick.group(1))
        entry.update({
            "work_us": work_us,
            "ms": round(work_us / 1000.0, 2),
            "game_us": int(tick.group(2)),
            "send_us": int(tick.group(3)),
            "steps": int(tick.group(4)),
        })
    return entry


def strip_log_prefix(line):
    line = line.lstrip("\ufeff")
    if "^" in line:
        line = re.sub(r"\^[0-9]", "", line)
    return LOG_PREFIX.sub("", line)


def unused_udp_port():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def refuse_parallel_game(allow_running=False):
    """Refuse to boot a QA capture beside a human client or another match server.

    Both the retail client and the old C1 client count: the QA capture runs a
    second 149 MB instrumented server, and its frame budget is not free.
    """
    if allow_running:
        return
    result = subprocess.run(["tasklist", "/FO", "CSV", "/NH"], capture_output=True,
                            text=True, check=True)
    names = {line.split(",", 1)[0].strip('"').lower() for line in result.stdout.splitlines()}
    active = sorted(name for name in names
                    if name in ("c1.exe", "codomp_client_shipretail.exe")
                    or name.startswith(("codol_dedrun", "codomp_319")))
    if active:
        raise RuntimeError("spec QA refused while a client or match server is running: "
                           + ", ".join(active) + " (close it, or pass --allow-running)")


def rcon(port, password, command, timeout=1.0):
    message = b"\xff\xff\xff\xffrcon \"" + password.encode("ascii") + b"\" " + command.encode("ascii")
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        sock.settimeout(timeout)
        sock.sendto(message, ("127.0.0.1", port))
        try:
            raw = sock.recv(65536)
        except (socket.timeout, ConnectionResetError):
            return ""
    # IW rcon prefixes the reply with 0xffffffff + "print\n"; strip on the
    # bytes, because decoding with errors="replace" would hide the 0xff run.
    if raw.startswith(b"\xff\xff\xff\xff"):
        raw = raw[4:]
    if raw.startswith(b"print\n"):
        raw = raw[6:]
    return raw.decode("ascii", errors="replace").strip()


def resolve_relative_paths(tokens, server_root):
    """Make path-valued cvars absolute.

    start-server.ps1 emits them relative to its own bin/ because that is the
    working directory it launches with. The instrumented worktree exe lives in
    a different bin/, so a relative codol_zonePath resolved against the wrong
    directory and the mount failed (2026-12-04 capture). Resolve them here.
    """
    base = Path(server_root) / "bin"
    out = []
    for token in tokens:
        parts = token.split(None, 2)
        if len(parts) == 3 and parts[0] == "+set" and parts[1].startswith("codol_"):
            value = parts[2]
            unquoted = value.strip('"')
            if unquoted.startswith(("..\\", "..\\", ".\\")):
                resolved = (base / unquoted).resolve()
                token = f'+set {parts[1]} "{resolved}"'
            elif unquoted.startswith(("../", "./")):
                resolved = (base / unquoted.replace("/", "\\")).resolve()
                token = f'+set {parts[1]} "{resolved}"'
        out.append(token)
    return out


def is_map_command(token):
    return token.split(" ", 1)[0].lstrip("+") in ("devmap", "map")


def prepare(server_root, exe, args):
    """start-server.ps1 -PrepareOnly returns the exe and its argument lines."""
    command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
               "-File", str(server_root / "start-server.ps1"),
               "-Exe", str(exe), "-PrepareOnly", *args]
    done = subprocess.run(command, capture_output=True, text=True, cwd=server_root)
    if done.returncode != 0:
        raise RuntimeError("start-server.ps1 -PrepareOnly failed:\n" + done.stdout + done.stderr)
    lines = [line.strip() for line in done.stdout.splitlines() if line.strip()]
    exe_path = lines[0]
    tokens = [line for line in lines[1:]
              if line.startswith(("+", "exec ")) or is_map_command(line)]
    if not tokens or not any(is_map_command(t) for t in tokens):
        raise RuntimeError("unexpected PrepareOnly output:\n" + done.stdout)
    return exe_path, tokens


def arg_value(tokens, name, default=""):
    """Read a cvar from either token shape PrepareOnly can produce: a whole
    ``+set name value`` line, or three separate tokens."""
    for i, token in enumerate(tokens):
        if token == "+set" and i + 2 < len(tokens) and tokens[i + 1] == name:
            return tokens[i + 2].strip('"')
        if token.startswith("+set "):
            parts = token.split(None, 2)
            if len(parts) == 3 and parts[1] == name:
                return parts[2].strip('"')
    return default


def qa_cvars(developer, bots):
    """The cvars this capture needs. Written into codomp319.cfg as well: the
    engine applies its own +exec after the command-line +set list, and script
    dvars (scr_*) are write-protected once the match has started, so a +set
    after the map does not always win."""
    return [
        ("codol_debugTrace", "2"),
        ("codol_319TraceActors", "1"),
        ("codol_319TraceAnims", "1"),
        ("codol_319TraceTorso", "1"),
        ("codol_319TraceCorpses", "1"),
        ("codol_319TracePmWeapon", "1"),
        ("bg_weaponTraceAds", "1"),
        ("codol_traceUsercmdBase", "2"),
        ("codol_319TraceMove", "1"),
        ("codol_specStrict", "0"),
        ("logfile", "2"),
        ("developer", str(developer)),
        ("developer_script", str(developer)),
        ("scr_codol_bots", str(bots)),
        ("scr_r1xo_wait_for_human", "0"),
        ("scr_dm_scorelimit", "0"),
        ("scr_dm_timelimit", "0"),
        ("scr_combat_scorelimit", "0"),
        ("scr_combat_timelimit", "0"),
        # The worktree overlay, not the staged copy: the dispatcher and the
        # builtin it calls are edited together here, and a stale staged
        # overlay silently runs the old killstreak path.
        ("codol_scriptNativeOverlay", str(ROOT / "scripts" / "overlay319")),
    ]


def write_cfg(home, cvars):
    """Apply the cvars to the home's codomp319.cfg, the file the launcher
    writes from its template on every start and tells operators to edit."""
    path = Path(home) / "main" / "codomp319.cfg"
    if not path.exists():
        return
    text = path.read_text(encoding="utf-8", errors="replace")
    for name, value in cvars:
        pattern = re.compile(r"^(\s*set\s+" + re.escape(name) + r"\s+)(\S+)(.*)$",
                             re.MULTILINE | re.IGNORECASE)
        if pattern.search(text):
            text = pattern.sub(lambda m, v=value: m.group(1) + v + m.group(3), text)
        else:
            text += f"\nset {name} {value}\n"
    path.write_text(text, encoding="utf-8")


def with_traces(tokens, cvars):
    staged = cvars
    extra = []
    for name, value in staged:
        extra += ["+set", name, value]
    # Twice on purpose. start-server.ps1's own +exec codomp319.cfg is applied
    # after the command-line +set list (the cfg's scr_codol_bots 4 won over a
    # +set 2 in a 2026-12-04 capture), so the overrides are repeated after the
    # map command, which the engine processes last. The pre-map copy exists so
    # the map load itself runs with the trace level and developer mode set.
    for i, token in enumerate(tokens):
        if is_map_command(token):
            return tokens[:i] + extra + tokens[i:] + extra
    return tokens + extra + extra


def wait_for_status(port, password, predicate, process, seconds, label):
    deadline = time.monotonic() + seconds
    last = ""
    while time.monotonic() < deadline:
        if process.poll() is not None:
            raise AssertionError(f"server exited with {process.returncode} while waiting for {label}")
        last = rcon(port, password, "r1xo_status")
        if predicate(last):
            return last
        time.sleep(0.5)
    raise AssertionError(f"timed out waiting for {label}; last status: {last!r}")


def streak_probe(exe_path, server_root, args, out):
    """Second boot with developer 1.

    The killstreak test hook in ``_codol_bots.gsc`` returns immediately unless
    ``developer > 0``, so it cannot run in the production-semantics capture.
    This phase only exercises the GSC killstreak dispatcher; its known
    /# ... #/ developer-block errors stay waived.
    """
    port = unused_udp_port()
    prepared = ["-Mode", "mp", "-Port", str(port), "-Map", args.map,
                "-Gametype", args.gametype, "-NoMaster", "-Cheats"]
    _, tokens = prepare(server_root, Path(exe_path), prepared)
    tokens = resolve_relative_paths(tokens, server_root)
    cvars = qa_cvars(1, 2) + [
        # Bots grant themselves one reward of every category and use it, the
        # only headless way to drive usedKillstreak and the reward handlers.
        ("scr_codol_bot_ks_test", "1"),
        ("scr_codol_bot_goal_log", "1"),
    ]
    tokens = with_traces(tokens, cvars)
    password = arg_value(tokens, "rcon_password", "r1modlocal")
    home = arg_value(tokens, "fs_homepath")
    write_cfg(home, cvars)
    log = (Path(exe_path).resolve().parent / home).resolve() / "main" / "qconsole.log"
    offset = log.stat().st_size if log.exists() else 0
    stdout = (out / "streak.stdout").open("wb")
    stderr = (out / "streak.stderr").open("wb")
    command = f'"{exe_path}" ' + " ".join(tokens)
    env = dict(os.environ, CODOL_NO_ERROR_BOX="1")
    process = subprocess.Popen(command, cwd=Path(exe_path).parent, stdin=subprocess.DEVNULL,
                               stdout=stdout, stderr=stderr, env=env,
                               creationflags=subprocess.CREATE_NO_WINDOW)
    result = {"state_marker": 0, "activated_marker": 0, "arity": 0, "requests": []}
    try:
        wait_for_status(port, password, lambda s: "bots=2" in s, process, 120, "2 probe bots")
        time.sleep(args.streak_seconds)
        requests = ("give 0 uav_mp", "state 0", "activate 0 uav_mp",
                    "give 0 counter_uav_mp", "activate 0 counter_uav_mp")
        for request in requests:
            reply = rcon(port, password, f'set scr_codol_usekillstreak "{request}"')
            result["requests"].append({"request": request, "reply": reply[:120]})
            time.sleep(3.0)
        time.sleep(2.0)
        text = log.read_text(encoding="utf-8", errors="replace")[offset:]
        result["trace_events"] = {}
        result["refusal_reasons"] = {}
        result["active_max_ms"] = 0
        for raw_line in text.splitlines():
            clean_line = strip_log_prefix(raw_line)
            match = re.match(r"^CoDOL streak: ev=(\S+).*? \| (.*)$", clean_line)
            if not match:
                continue
            event, detail = match.group(1), match.group(2)
            result["trace_events"][event] = result["trace_events"].get(event, 0) + 1
            if event == "refused" and "reason=" in detail:
                reason = detail.split("reason=", 1)[1]
                result["refusal_reasons"][reason] = \
                    result["refusal_reasons"].get(reason, 0) + 1
            elif event == "active":
                m = re.search(r"elapsed=(\d+)", detail)
                if m:
                    result["active_max_ms"] = max(result["active_max_ms"], int(m.group(1)))
        result["state_marker"] = text.count("CoDOL killstreak test: state ")
        result["activated_marker"] = text.count(" activated ")
        result["arity"] = len(UAV_ARITY.findall(text))
        result["uav_arity"] = text.count("too many parameters: (file 'maps/mp/killstreaks/_uav.gsc'")
        result["airdrop_arity"] = text.count("too many parameters: (file 'maps/mp/killstreaks/_airdrop.gsc'")
        return result
    finally:
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
        stdout.close()
        stderr.close()
        if not args.keep:
            for name in ("streak.stdout", "streak.stderr"):
                try:
                    (out / name).unlink()
                except OSError:
                    pass


def collect_demos(folder, since):
    files = []
    if folder.exists():
        for path in sorted(folder.glob("*.dm_1"), key=lambda p: p.stat().st_mtime):
            if path.stat().st_mtime < since - 2:
                continue
            entry = {"path": str(path), "size": path.stat().st_size}
            try:
                entry.update(parse_demo(path.read_bytes()))
            except (DemoError, OSError) as error:
                entry["error"] = str(error)
            files.append(entry)
    return {"files": files}


def parse_log(text):
    metrics = {
        "script_errors": 0,
        "script_error_groups": {},
        "waived_errors": 0,
        "spec_violations": 0,
        "spec_entries": [],
        "pmove_fallbacks": 0,
        "pmove_fallbacks_human": 0,
        "pmove_fallbacks_bot": 0,
        "fallback_rows": [],
        "spec_during_restart": 0,
        "spec_restart_entries": [],
        "spec_restart_max_ms": 0.0,
        "spec_during_initial_spawn": 0,
        "spec_initial_spawn_entries": [],
        "spec_initial_spawn_max_ms": 0.0,
        "pmove_prediction_rows": 0,
        "pmove_diverged": 0,
        "pmove_frames": 0,
        "rov_toofar": 0,
        "mantle_starts": 0,
        "mantle_ends": 0,
        "mantle_imbalance": 0,
        "mantle_strand": 0,
        "mantle_per_client": {},
        "anim_rows": 0,
        "anim_mantle_rows": 0,
        "anim_mantle_names": {},
        "uav_arity_errors": 0,
        "viewangle_rows": 0,
        "streak_events": {},
        "streak_by_name": {},
        "streak_refusals": {},
        "streak_active_max_ms": 0,
    }
    lines = text.splitlines()
    restart_index = None
    initial_spawn_ts = None
    saw_initial_boot_marker = False
    for index, raw_line in enumerate(lines):
        ts = parse_log_ts(raw_line)
        if "CoDOL lifecycle: map_restart" in raw_line:
            restart_index = index
        line = strip_log_prefix(raw_line)
        if restart_index is None:
            if (line.startswith("Going from CS_FREE to CS_CONNECTED")
                    or line.startswith("CoDOL ps: client ")
                    or line.startswith("3.19 PM_Weapon: ")
                    or line.startswith("Hitch warning:")):
                saw_initial_boot_marker = True
                if initial_spawn_ts is None and ts is not None:
                    initial_spawn_ts = ts
        if line.startswith("CoDOL C1 mantle start"):
            match = MANTLE_START.search(line)
            if match:
                client = int(match.group(1))
                metrics["mantle_starts"] += 1
                per = metrics["mantle_per_client"].setdefault(client, {"start": 0, "end": 0})
                per["start"] += 1
        elif line.startswith("CoDOL C1 mantle end"):
            match = MANTLE_END.search(line)
            if match:
                client = int(match.group(1))
                metrics["mantle_ends"] += 1
                per = metrics["mantle_per_client"].setdefault(client, {"start": 0, "end": 0})
                per["end"] += 1
                # A completed mantle must have cleared C1_EF_MANTLE (0x10000).
                if int(match.group(13), 16) & 0x10000:
                    metrics["mantle_strand"] += 1
        elif line.startswith("CoDOL pmerr fallback:"):
            match = FALLBACK.search(line)
            if match:
                bot = match.group(2)
                metrics["pmove_fallbacks"] += 1
                if bot is None or bot == "1":
                    metrics["pmove_fallbacks_bot"] += 1
                else:
                    metrics["pmove_fallbacks_human"] += 1
                if len(metrics["fallback_rows"]) < 10:
                    metrics["fallback_rows"].append(
                        {"client": int(match.group(1)), "bot": bot,
                         "time": int(match.group(3)), "reason": int(match.group(4))})
        elif line.startswith("CoDOL pmerr: "):
            metrics["pmove_prediction_rows"] += 1
            if PEMR.search(line):
                metrics["viewangle_rows"] += 1
        elif line.startswith("CoDOL pmerr sum:"):
            match = PEMR_SUM.search(line)
            if match:
                metrics["pmove_diverged"] += int(match.group(2))
                metrics["pmove_frames"] += int(match.group(3))
        elif line.startswith("CoDOL rov:"):
            match = ROV.search(line)
            if match:
                metrics["rov_toofar"] += int(match.group(2))
        elif line.startswith("CoDOL action anims:"):
            metrics["anim_rows"] += 1
            match = ANIM_MANTLE.search(line)
            if match:
                metrics["anim_mantle_rows"] += 1
                name = match.group(5)
                metrics["anim_mantle_names"][name] = metrics["anim_mantle_names"].get(name, 0) + 1
        elif line.startswith("CoDOL streak: "):
            match = STREAK.search(line)
            if match:
                event = match.group(1)
                metrics["streak_events"][event] = metrics["streak_events"].get(event, 0) + 1
                detail = match.group(4)
                fields = dict(part.split("=", 1) for part in detail.split()
                              if "=" in part)
                streak = fields.get("streak", "?")
                per = metrics["streak_by_name"].setdefault(streak, {})
                per[event] = per.get(event, 0) + 1
                if event == "refused":
                    reason = detail.split("reason=", 1)[-1] if "reason=" in detail else "?"
                    metrics["streak_refusals"][reason] = \
                        metrics["streak_refusals"].get(reason, 0) + 1
                elif event == "active":
                    try:
                        elapsed = int(fields.get("elapsed", "0"))
                    except ValueError:
                        elapsed = 0
                    metrics["streak_active_max_ms"] = max(metrics["streak_active_max_ms"], elapsed)
        elif line.startswith("[SPEC:") or "[SPEC:" in line:
            match = SPEC.search(line)
            if match:
                entry = parse_tick_entry(match)
                # A TICK overrun recorded after an rcon map_restart is the map
                # load itself (measured 190 ms), not a steady-state budget miss.
                if (restart_index is not None and index > restart_index
                        and match.group(1) == "TICK"):
                    metrics["spec_during_restart"] += 1
                    if len(metrics["spec_restart_entries"]) < 20:
                        metrics["spec_restart_entries"].append(entry)
                    if "ms" in entry:
                        metrics["spec_restart_max_ms"] = max(
                            metrics["spec_restart_max_ms"], entry["ms"])
                    continue
                # A TICK overrun during initial bot/player connect & lazy one-time
                # precache (BG_WeaponDefEnsureLoaded / V461_AttachBuild / catch-up steps)
                # is the initial-spawn boot storm, not a steady-state tick miss.
                if match.group(1) == "TICK" and saw_initial_boot_marker:
                    within_window = True
                    if ts is not None and initial_spawn_ts is not None:
                        dt = ts - initial_spawn_ts
                        if dt < 0:
                            dt += 86400.0
                        within_window = dt <= INITIAL_SPAWN_WINDOW_S
                    if within_window:
                        metrics["spec_during_initial_spawn"] += 1
                        if len(metrics["spec_initial_spawn_entries"]) < 20:
                            metrics["spec_initial_spawn_entries"].append(entry)
                        if "ms" in entry:
                            metrics["spec_initial_spawn_max_ms"] = max(
                                metrics["spec_initial_spawn_max_ms"], entry["ms"])
                        continue
                metrics["spec_violations"] += 1
                if len(metrics["spec_entries"]) < 20:
                    metrics["spec_entries"].append(entry)
        elif SCRIPT_ERROR.match(line.strip()):
            metrics["script_errors"] += 1
            detail = strip_log_prefix(lines[index + 1]).strip() if index + 1 < len(lines) else ""
            match = SCRIPT_ERROR_LINE.match(detail)
            key = (match.group(2) if match else "?") + ":" + (match.group(3) if match else "?")
            key = re.sub(r"\d+", "N", key)
            metrics["script_error_groups"][key] = metrics["script_error_groups"].get(key, 0) + 1
            if any(waived in detail for waived in WAIVED_ERRORS):
                metrics["waived_errors"] += 1
            if UAV_ARITY.search(detail):
                metrics["uav_arity_errors"] += 1
    starts = sum(per["start"] for per in metrics["mantle_per_client"].values())
    ends = sum(per["end"] for per in metrics["mantle_per_client"].values())
    metrics["mantle_imbalance"] = abs(starts - ends)
    return metrics


def evaluate(metrics, endgame):
    failures = []
    notes = []
    hard_errors = metrics["script_errors"] - metrics["waived_errors"]
    if hard_errors:
        failures.append(f"{hard_errors} script runtime error(s): "
                        + ",".join(f"{k}x{v}" for k, v in
                                   sorted(metrics["script_error_groups"].items(),
                                          key=lambda kv: -kv[1])[:5]))
    if metrics["spec_violations"]:
        failures.append(f"{metrics['spec_violations']} engine spec violation(s)")
    if metrics["pmove_fallbacks_human"]:
        failures.append(f"{metrics['pmove_fallbacks_human']} human command(s) fell back to the "
                        "retained IW3 Pmove")
    if metrics["mantle_imbalance"]:
        failures.append(f"{metrics['mantle_imbalance']} mantle start(s) without a matching end")
    if metrics["mantle_strand"]:
        failures.append(f"{metrics['mantle_strand']} completed mantle(s) left C1_EF_MANTLE set")
    if metrics["mantle_starts"] == 0:
        notes.append("no mantle observed -- extend --seconds or pick a map with mantle brushes")
    if metrics["anim_rows"] == 0:
        notes.append("no body-animation rows -- codol_319TraceAnims/Torso may not have reached a client")
    demos = metrics.get("demo", {}).get("files", [])
    if metrics.get("demo") is not None and metrics["demo"].get("humans"):
        if not demos:
            failures.append("demo probe recorded no .dm_1 file")
        for entry in demos:
            if entry.get("error"):
                failures.append(f"demo {Path(entry['path']).name}: {entry['error']}")
            elif not entry.get("archives"):
                failures.append(f"demo {Path(entry['path']).name}: no per-command archive records")
    if (metrics.get("demo") is not None and not metrics["demo"].get("humans")
            and not metrics["demo"].get("forced")):
        notes.append("demo probe skipped: no human client (a bot is never sent snapshots, so its "
                     "demo can only hold the gamestate)")
    streak = metrics.get("streak")
    if streak:
        if not streak["state_marker"]:
            failures.append("killstreak test hook never reported a reward state")
        if not streak["activated_marker"]:
            failures.append("killstreak dispatcher never activated a reward")
        if not streak.get("trace_events"):
            failures.append("killstreak dispatcher produced no codol_kstreak_trace events")
    if endgame and metrics.get("endgame_scr_gameended") != "1":
        failures.append("endgame never set scr_gameended=1")
    if endgame and metrics.get("endgame_scr_gameended") == "1" and not metrics.get("endgame_spawns"):
        failures.append("intermission respawned no player (spawnIntermission produced no spawn)")
    return failures, notes


def write_report(out, metrics, failures, notes, run):
    hard = json.dumps({"failures": failures, "notes": notes}, indent=2)
    (out / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n", encoding="utf-8")
    rows = [
        ("map / gametype", f"{run['map']} / {run['gametype']}"),
        ("bots", str(run["bots"])),
        ("developer (script semantics)", str(run["developer"])),
        ("duration", f"{run['duration']}s"),
        ("script runtime errors", str(metrics["script_errors"] - metrics["waived_errors"])),
        ("  waived (bot secure profile)", str(metrics["waived_errors"])),
        ("engine spec violations", str(metrics["spec_violations"])),
        ("  initial-spawn [SPEC:TICK] (waived)",
         f"{metrics['spec_during_initial_spawn']} (max {metrics['spec_initial_spawn_max_ms']:.2f} ms)"
         if metrics["spec_during_initial_spawn"] else "0"),
        ("  map_restart [SPEC:TICK] (waived)",
         f"{metrics['spec_during_restart']} (max {metrics['spec_restart_max_ms']:.2f} ms)"
         if metrics["spec_during_restart"] else "0"),
        ("retained-IW3 Pmove fallbacks", f"{metrics['pmove_fallbacks']} "
         f"(human {metrics['pmove_fallbacks_human']}, bot {metrics['pmove_fallbacks_bot']})"),
        ("mantle starts / ends", f"{metrics['mantle_starts']} / {metrics['mantle_ends']}"),
        ("mantle EF_MANTLE strands", str(metrics["mantle_strand"])),
        ("body-animation rows", str(metrics["anim_rows"])),
        ("  mantle anim rows", str(metrics["anim_mantle_rows"])),
        ("prediction rows (human only)", str(metrics["pmove_prediction_rows"])),
        ("prediction diverged / frames", f"{metrics['pmove_diverged']} / {metrics['pmove_frames']}"),
        ("rov toofar", str(metrics["rov_toofar"])),
        ("demo files", str(len(metrics.get("demo", {}).get("files", [])))),
        ("demo messages / archives", ", ".join(
            f"{d.get('messages', '?')}/{d.get('archives', '?')}"
            for d in metrics.get("demo", {}).get("files", [])) or "none"),
        ("demo archive span (u)", ", ".join(
            "x".join(f"{v:.0f}" for v in d.get("archive_span", []))
            for d in metrics.get("demo", {}).get("files", [])) or "none"),
        ("endgame respawns after scr_gameended", str(metrics.get("endgame_spawns", "n/a"))),
        ("streak events", ", ".join(f"{k}={v}" for k, v in
                                    sorted(metrics["streak_events"].items())) or "none"),
        ("streak refusal reasons", "; ".join(f"{k} x{v}" for k, v in
                                             sorted(metrics["streak_refusals"].items()))
         or "none"),
        ("streak active span (s)", f"{metrics['streak_active_max_ms'] / 1000:.0f}"),
        ("killstreak arity errors", str(metrics["uav_arity_errors"]
                                       + (metrics.get("streak", {}).get("arity") or 0))),
    ]
    text = ["# 3.19 spec QA capture", "",
            "Verdict: " + ("**FAIL**" if failures else "**PASS**"), "",
            "| metric | value |", "|---|---|"]
    text += [f"| {name} | {value} |" for name, value in rows]
    if metrics["script_error_groups"]:
        text += ["", "## Script runtime errors", "", "| file:line | count |", "|---|---|"]
        text += [f"| {key} | {count} |" for key, count in
                 sorted(metrics["script_error_groups"].items(), key=lambda kv: -kv[1])[:20]]
    if metrics["streak_by_name"]:
        text += ["", "## Killstreak events", "",
                 "| streak | events |", "|---|---|"]
        for streak in sorted(metrics["streak_by_name"]):
            events = ", ".join(f"{k}={v}" for k, v in
                               sorted(metrics["streak_by_name"][streak].items()))
            text.append(f"| {streak} | {events} |")
    if metrics["spec_initial_spawn_entries"]:
        text += ["", "## Initial-spawn [SPEC:TICK] (boot storm)", ""]
        text += [f"- `{e['category']}` {e['file']}:{e['line']} "
                 f"({e['ms']:.2f} ms) {e['detail']}" if "ms" in e else
                 f"- `{e['category']}` {e['file']}:{e['line']} {e['detail']}"
                 for e in metrics["spec_initial_spawn_entries"]]
    if metrics["spec_restart_entries"]:
        text += ["", "## map_restart [SPEC:TICK] (waived)", ""]
        text += [f"- `{e['category']}` {e['file']}:{e['line']} "
                 f"({e['ms']:.2f} ms) {e['detail']}" if "ms" in e else
                 f"- `{e['category']}` {e['file']}:{e['line']} {e['detail']}"
                 for e in metrics["spec_restart_entries"]]
    if metrics["spec_entries"]:
        text += ["", "## Spec violations", ""]
        text += [f"- `{e['category']}` {e['file']}:{e['line']} {e['detail']}"
                 for e in metrics["spec_entries"]]
    if failures:
        text += ["", "## Failures", ""] + [f"- {f}" for f in failures]
    if notes:
        text += ["", "## Notes", ""] + [f"- {n}" for n in notes]
    (out / "report.md").write_text("\n".join(text) + "\n", encoding="utf-8")
    (out / "verdict.json").write_text(hard + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--server-root", type=Path, default=DEFAULT_SERVER_ROOT)
    parser.add_argument("--exe", type=Path, default=DEFAULT_EXE,
                        help="debug build; run tools/BUILD-CODOL-DEBUG.ps1 first")
    parser.add_argument("--out", type=Path, default=ROOT / "obj" / "spec-qa")
    parser.add_argument("--map", default="mp_killhouse_sh")
    parser.add_argument("--gametype", default="dm")
    parser.add_argument("--bots", type=int, default=4)
    parser.add_argument("--seconds", type=int, default=45)
    parser.add_argument("--developer", type=int, choices=(0, 1), default=0,
                        help="1 enables /# ... #/ developer script blocks (debug default)")
    parser.add_argument("--endgame", action="store_true",
                        help="after the soak, restart with scorelimit 1 and wait for scr_gameended")
    parser.add_argument("--endgame-wait", type=int, default=90)
    parser.add_argument("--endgame-settle", type=int, default=20,
                        help="seconds after scr_gameended before stopping: the "
                             "final killcam is 10 s, then displayGameEnd, then "
                             "spawnIntermission")
    parser.add_argument("--demo-probe", dest="demo_probe", action="store_true", default=True,
                        help="record a server demo of every active client and validate it (default)")
    parser.add_argument("--no-demo-probe", dest="demo_probe", action="store_false")
    parser.add_argument("--demo-seconds", type=int, default=20)
    parser.add_argument("--demo-force", action="store_true",
                        help="record even with no human (structural check only: bots get no snapshots)")
    parser.add_argument("--streak-probe", dest="streak_probe", action="store_true", default=True,
                        help="second developer-1 boot for the developer-gated killstreak hook (default)")
    parser.add_argument("--no-streak-probe", dest="streak_probe", action="store_false")
    parser.add_argument("--streak-seconds", type=int, default=18)
    parser.add_argument("--allow-running", action="store_true",
                        help="boot even while a client or another match server is running")
    parser.add_argument("--dry-run", action="store_true",
                        help="print the resolved command line and exit; boots nothing")
    parser.add_argument("--port", type=int, default=0,
                        help="UDP port for the primary soak server (default: unused ephemeral port)")
    parser.add_argument("--keep", action="store_true", help="keep the server stdout/err files")
    args = parser.parse_args()

    exe = args.exe.resolve()
    server_root = args.server_root.resolve()
    for required in (exe, server_root / "start-server.ps1"):
        if not required.exists():
            raise SystemExit(f"missing: {required}")
    port = args.port if args.port else (unused_udp_port() if not args.dry_run else 28999)
    out = args.out / time.strftime("%Y%m%d-%H%M%S")
    out.mkdir(parents=True, exist_ok=True)

    prepared = ["-Mode", "mp", "-Port", str(port), "-Map", args.map,
                "-Gametype", args.gametype, "-NoMaster", "-Cheats"]
    exe_path, tokens = prepare(server_root, exe, prepared)
    tokens = resolve_relative_paths(tokens, server_root)
    cvars = qa_cvars(args.developer, args.bots)
    tokens = with_traces(tokens, cvars)
    password = arg_value(tokens, "rcon_password", "r1modlocal")
    home = arg_value(tokens, "fs_homepath")
    write_cfg(home, cvars)
    log = (Path(exe_path).resolve().parent / home).resolve() / "main" / "qconsole.log"
    command = f'"{exe_path}" ' + " ".join(tokens)
    if args.dry_run:
        print(f"exe   : {exe_path}")
        print(f"log   : {log}")
        print(f"rcon  : {password}")
        print(command)
        return 0
    refuse_parallel_game(args.allow_running)
    start_offset = log.stat().st_size if log.exists() else 0

    stdout = (out / "server.stdout").open("wb")
    stderr = (out / "server.stderr").open("wb")
    command = f'"{exe_path}" ' + " ".join(tokens)
    (out / "command.txt").write_text(command + "\n", encoding="utf-8")
    # A debug-build Com_Error would otherwise open a modal box and hang the
    # capture; the console log stays the evidence.
    env = dict(os.environ, CODOL_NO_ERROR_BOX="1")
    process = subprocess.Popen(command, cwd=Path(exe_path).parent, stdin=subprocess.DEVNULL,
                               stdout=stdout, stderr=stderr, env=env,
                               creationflags=subprocess.CREATE_NO_WINDOW)
    start = time.monotonic()
    metrics = {}
    run = {"map": args.map, "gametype": args.gametype, "bots": args.bots,
           "developer": args.developer, "duration": 0}
    try:
        status = wait_for_status(port, password, lambda s: f"bots={args.bots}" in s,
                                 process, 120, f"{args.bots} bots")
        print("ready:", status.strip())

        deadline = start + args.seconds
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise AssertionError(f"server exited with {process.returncode} during soak")
            time.sleep(5)
        demo = None
        if args.demo_probe:
            live = rcon(port, password, "r1xo_status")
            humans = int(re.search(r"humans=(\d+)", live).group(1)) if "humans=" in live else 0
            if humans < 1 and not args.demo_force:
                # SV_SendClientMessages skips NA_BOT before building a snapshot,
                # so a recorded bot gets the gamestate and nothing else. Only a
                # human stream can exercise the snapshot/archive records.
                metrics["demo"] = {"files": [], "humans": 0}
                print("demo probe skipped: no human client (bots receive no snapshots)")
            else:
                demo_started = time.time()
                reply = rcon(port, password, "record all")
                print("demo record:", reply[:160] or "(no reply)")
                time.sleep(args.demo_seconds)
                rcon(port, password, "stoprecord all")
                demo = collect_demos(Path(home) / "demos", demo_started)
                demo["humans"] = humans
                demo["forced"] = humans < 1
                metrics["demo"] = demo
                print("demo files:", [d["path"] for d in demo["files"]])

        if args.endgame:
            rcon(port, password, "set scr_dm_scorelimit 1")
            rcon(port, password, "set scr_combat_scorelimit 1")
            rcon(port, password, "map_restart")
            # map_restart re-runs the gametype and re-adds the bots; the score
            # limit applies only once they are fighting again.
            try:
                wait_for_status(port, password, lambda s: f"bots={args.bots}" in s,
                                process, 60, f"{args.bots} bots after map_restart")
            except AssertionError:
                pass
            deadline = time.monotonic() + args.endgame_wait
            ended = ""
            while time.monotonic() < deadline:
                if process.poll() is not None:
                    ended = f"server-exit:{process.returncode}"
                    break
                # No `get` command exists; a bare cvar name prints its value.
                ended = rcon(port, password, "scr_gameended")
                if re.search(r'is:\s*"?1"?', ended):
                    break
                time.sleep(1.0)
            metrics["endgame_scr_gameended"] = "1" if re.search(r'is:\s*"?1"?', ended) else ended[:120]
            print("endgame:", ended[:160])
            if metrics["endgame_scr_gameended"] == "1":
                # endGame() sets the dvar before displayGameEnd and before the
                # players are respawned for intermission; sample the window.
                settle_offset = log.stat().st_size if log.exists() else 0
                time.sleep(args.endgame_settle)
                tail = (log.read_text(encoding="utf-8", errors="replace")[settle_offset:]
                        if log.exists() else "")
                metrics["endgame_spawns"] = len(
                    re.findall(r"CoDOL ps: client \d+ spawnTime", tail))
                metrics["endgame_postgame_lines"] = [
                    line for line in tail.splitlines()
                    if re.search(r"postgame|intermission|game_ended|spawnTime", line, re.I)
                ][:10]
                print("endgame spawns:", metrics["endgame_spawns"])
        run["duration"] = int(time.monotonic() - start)
        metrics.update(parse_log(log.read_text(encoding="utf-8", errors="replace")[start_offset:]))
    finally:
        if process.poll() is None:
            rcon(port, password, "quit")
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.terminate()
                try:
                    process.wait(timeout=8)
                except subprocess.TimeoutExpired:
                    process.kill()
        stdout.close()
        stderr.close()
        if not args.keep:
            for name in ("server.stdout", "server.stderr"):
                try:
                    (out / name).unlink()
                except OSError:
                    pass
        crashes = sorted(Path(exe_path).parent.glob("codol_crash_*.dmp"))
        if crashes:
            print("minidumps written:", ", ".join(str(p) for p in crashes[-3:]))

    # The streak hook is developer-gated, so it needs its own developer-1 boot;
    # run it only after the production capture's server has exited.
    if args.streak_probe:
        metrics["streak"] = streak_probe(exe_path, server_root, args, out)
        probe_events = metrics["streak"].get("trace_events", {})
        for event, count in probe_events.items():
            metrics["streak_events"][event] = metrics["streak_events"].get(event, 0) + count
        for reason, count in metrics["streak"].get("refusal_reasons", {}).items():
            metrics["streak_refusals"][reason] = \
                metrics["streak_refusals"].get(reason, 0) + count
        metrics["streak_active_max_ms"] = max(metrics["streak_active_max_ms"],
                                              metrics["streak"].get("active_max_ms", 0))
        print("streak probe:", metrics["streak"]["state_marker"], "state,",
              metrics["streak"]["activated_marker"], "activated,",
              metrics["streak"]["arity"], "arity error(s),", probe_events)
    failures, notes = evaluate(metrics, args.endgame)
    write_report(out, metrics, failures, notes, run)

    print(f"\ncapture: {out}")
    print((out / "report.md").read_text(encoding="utf-8"))
    if failures:
        print(f"FAIL: {len(failures)} hard invariant(s)")
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
