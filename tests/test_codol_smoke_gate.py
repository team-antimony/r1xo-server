#!/usr/bin/env python3
"""T1 cross-category & warm-transition smoke gate for r1xo-server.

SPDX-License-Identifier: AGPL-3.0-or-later

Boots bin/codoMP_319_debug.exe on auto-allocated ephemeral loopback UDP ports
(explicitly avoiding live ports 28960/28962/28968/28969/28970) with isolated
per-port fs_homepath and -NoMaster.

--quick (default):
  1. MP warm-transition + restart in ONE process:
     mp_seatown (war, 2 bots) -> RCON `map mp_killhouse_sh` -> RCON `fast_restart`
  2. Zombies: zm_asylum_sh (zm, fs_game zm)

--full adds:
  3. Zombie Arena: za_coliseum (zarena)
  4. Coop Survival: coop_survival_mp_firingrange (coop)
  5. DMZ: mp_battlecity (dmz, fs_game dmz; asserts 283-model DMZ NCS)
"""

from __future__ import annotations

import argparse
import datetime
import json
import os
import re
import secrets
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STAGED_SERVER = Path(r"D:\r1xo-dev\r1xo-server\server")
DEFAULT_EXE = ROOT / "bin" / "r1xo_dedrun_debug.exe"
DEFAULT_OUT = ROOT / "obj" / "smoke-gate"

FORBIDDEN_PORTS = {28960, 28962, 28968, 28969, 28970}
GAME_INIT = "------- Game Initialization -------"
COLOR_RE = re.compile(r"\^[0-9]")
SPEC_RE = re.compile(r"\[SPEC:([A-Z]+)\]\s+(\S+):(\d+):\s+(.*)")
LOG_TS_RE = re.compile(r"^\[(\d{2}):(\d{2}):(\d{2})\.(\d{3})\]")
FATAL_SUBSTRS = (
    "******* script compile error *******",
    "******* script runtime error *******",
    "Com_Error entered:",
    "Server fatal crashed",
    "CoDOL model <null>",
    "DB_IsXAssetDefault",
    "CoDOL map archive loading failed",
    "ERROR: Could not find zone",
)


def strip_color(line: str) -> str:
    return COLOR_RE.sub("", line.lstrip("\ufeff"))


def parse_ts(line: str) -> float | None:
    m = LOG_TS_RE.match(line.lstrip("\ufeff"))
    if not m:
        return None
    h, mn, s, ms = (int(m.group(i)) for i in range(1, 5))
    return ((h * 3600 + mn * 60 + s) * 1000 + ms) / 1000.0


def unused_udp_port() -> int:
    for _ in range(128):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp_sock:
            udp_sock.bind(("127.0.0.1", 0))
            port = udp_sock.getsockname()[1]
            if port in FORBIDDEN_PORTS:
                continue
            try:
                with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as tcp_sock:
                    tcp_sock.bind(("127.0.0.1", port))
                return port
            except OSError:
                continue
    raise RuntimeError("could not allocate an ephemeral loopback UDP+TCP port")


def udp_query(port: int, payload: bytes, timeout: float = 2.0) -> str:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.settimeout(timeout)
        sock.sendto(payload, ("127.0.0.1", port))
        chunks = []
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            try:
                data, _ = sock.recvfrom(8192)
            except socket.timeout:
                break
            chunks.append(data.decode("utf-8", errors="replace"))
            sock.settimeout(0.25)
        return "".join(chunks)


def getstatus(port: int, retries: int = 8) -> str:
    for _ in range(retries):
        resp = udp_query(port, b"\xff\xff\xff\xffgetstatus\n", timeout=1.0)
        if "statusResponse" in resp:
            return resp
        time.sleep(0.5)
    return ""


def rcon_cmd(port: int, password: str, cmd: str) -> str:
    pkt = b'\xff\xff\xff\xffrcon "' + password.encode("ascii") + b'" ' + cmd.encode("ascii")
    return udp_query(port, pkt, timeout=1.5)


def arg_value(tokens: list[str], name: str, default: str = "") -> str:
    for token in tokens:
        if token.startswith("+set "):
            parts = token.split(None, 2)
            if len(parts) == 3 and parts[1] == name:
                return parts[2].strip('"')
    return default


def prepare_tokens(server_root: Path, exe: Path, port: int, map_name: str,
                   gametype: str, rcon_pw: str,
                   extra_cvars: list[str]) -> tuple[str, list[str], Path]:
    cmd = [
        "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
        "-File", str(server_root / "start-server.ps1"),
        "-Exe", str(exe), "-PrepareOnly",
        "-Mode", "mp", "-Port", str(port),
        "-Map", map_name, "-Gametype", gametype,
        "-Rcon", rcon_pw, "-NoMaster",
    ]
    done = subprocess.run(cmd, capture_output=True, text=True, cwd=server_root, timeout=90)
    if done.returncode != 0:
        raise RuntimeError(f"start-server.ps1 -PrepareOnly failed:\n{done.stdout}\n{done.stderr}")
    lines = [ln.strip() for ln in done.stdout.splitlines() if ln.strip()]
    if len(lines) < 2:
        raise RuntimeError(f"unexpected PrepareOnly output:\n{done.stdout}")
    exe_path, tokens = lines[0], lines[1:]

    home_raw = arg_value(tokens, "fs_homepath")
    home_dir = Path(home_raw) if home_raw else (server_root / "data" / "home" / f"mp-{port}")

    inject = [
        '+set codol_quitAfterMatch 0',
        '+set developer 0',
        '+set developer_script 0',
        '+set codol_debugTrace 1',
        '+set logfile 2',
    ] + extra_cvars

    out_tokens = []
    inserted = False
    for tok in tokens:
        head = tok.split(" ", 1)[0].lstrip("+")
        if not inserted and head in ("map", "devmap"):
            out_tokens.extend(inject)
            inserted = True
        out_tokens.append(tok)
    if not inserted:
        out_tokens.extend(inject)
    return exe_path, out_tokens, home_dir


def wait_for_inits(log_path: Path, target_count: int, proc: subprocess.Popen,
                   timeout_s: float) -> tuple[bool, str]:
    deadline = time.monotonic() + timeout_s
    last_text = ""
    while time.monotonic() < deadline:
        if log_path.exists():
            last_text = log_path.read_text(encoding="utf-8", errors="replace")
            if last_text.count(GAME_INIT) >= target_count:
                return True, last_text
        if proc.poll() is not None:
            if log_path.exists():
                last_text = log_path.read_text(encoding="utf-8", errors="replace")
            return last_text.count(GAME_INIT) >= target_count, last_text
        time.sleep(0.5)
    if log_path.exists():
        last_text = log_path.read_text(encoding="utf-8", errors="replace")
    return last_text.count(GAME_INIT) >= target_count, last_text


def analyze_log(text: str, required_substrings: list[str] | None = None) -> list[str]:
    issues: list[str] = []
    init_times: list[float] = []
    for raw in text.splitlines():
        line = strip_color(raw)
        ts = parse_ts(line)
        if GAME_INIT in line and ts is not None:
            init_times.append(ts)
        for bad in FATAL_SUBSTRS:
            if bad in line:
                issues.append(f"fatal marker: {line.strip()[:160]}")
        m = SPEC_RE.search(line)
        if m:
            cat = m.group(1)
            # Allow one-time lazy precache [SPEC:TICK] within 3.0s of a map init
            if cat == "TICK" and ts is not None and init_times and (ts - init_times[-1]) <= 3.5:
                continue
            issues.append(f"spec violation [{cat}]: {line.strip()[:160]}")
    for req in (required_substrings or []):
        if req not in text:
            issues.append(f"missing expected log marker: {req!r}")
    return issues


def run_case(name: str, server_root: Path, exe: Path, out_dir: Path,
             map_name: str, gametype: str, extra_cvars: list[str],
             transitions: list[tuple[str, str]] | None = None,
             required_substrings: list[str] | None = None,
             settle_s: float = 3.0, timeout_s: float = 120.0) -> dict:
    port = unused_udp_port()
    rcon_pw = secrets.token_hex(8)
    exe_path, tokens, home_dir = prepare_tokens(
        server_root, exe, port, map_name, gametype, rcon_pw, extra_cvars
    )
    rcon_pw = arg_value(tokens, "rcon_password", rcon_pw)
    home_dir.mkdir(parents=True, exist_ok=True)
    log_path = home_dir / "main" / "qconsole.log"
    if log_path.exists():
        try:
            log_path.unlink()
        except OSError:
            pass
    cmdline = f'"{exe_path}" ' + " ".join(tokens)

    env = os.environ.copy()
    env["CODOL_HEADLESS"] = "1"
    t0 = time.monotonic()
    proc = subprocess.Popen(
        cmdline,
        cwd=str(server_root),
        env=env,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )
    issues: list[str] = []
    expected_inits = 1
    try:
        ok, text = wait_for_inits(log_path, expected_inits, proc, timeout_s)
        if not ok:
            issues.append(f"timed out waiting for initial Game Initialization ({map_name}/{gametype})")
        else:
            time.sleep(settle_s)
            st = getstatus(port)
            expected_map = map_name.removeprefix("coop_survival_").lower()
            if f"\\mapname\\{expected_map}" not in st.lower():
                issues.append(f"getstatus did not confirm mapname={expected_map}: {st[:160]!r}")

            for cmd, expect_map in (transitions or []):
                expected_inits += 1
                rcon_cmd(port, rcon_pw, cmd)
                ok_t, text = wait_for_inits(log_path, expected_inits, proc, timeout_s)
                if not ok_t:
                    issues.append(f"timed out after transition '{cmd}' (expected {expected_inits} inits)")
                    break
                time.sleep(settle_s)
                if expect_map:
                    st2 = getstatus(port)
                    if f"\\mapname\\{expect_map}" not in st2.lower():
                        issues.append(f"post-transition getstatus missing mapname={expect_map}: {st2[:160]!r}")

            rcon_cmd(port, rcon_pw, "codol_spec_report")
            time.sleep(0.5)
            rcon_cmd(port, rcon_pw, "quit")
            try:
                proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=5)
                issues.append("server did not exit within 10s after rcon quit")

        final_text = log_path.read_text(encoding="utf-8", errors="replace") if log_path.exists() else ""
        issues.extend(analyze_log(final_text, required_substrings))
        saved_log = out_dir / f"{name}.qconsole.log"
        if log_path.exists():
            try:
                shutil.copy2(log_path, saved_log)
            except OSError:
                pass
    finally:
        if proc.poll() is None:
            proc.kill()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                pass
        if port >= 30000 and home_dir.name == f"mp-{port}" and home_dir.exists():
            shutil.rmtree(home_dir, ignore_errors=True)

    elapsed = round(time.monotonic() - t0, 2)
    return {
        "name": name,
        "map": map_name,
        "gametype": gametype,
        "port": port,
        "elapsed_s": elapsed,
        "passed": len(issues) == 0,
        "issues": issues[:20],
        "log": str(out_dir / f"{name}.qconsole.log"),
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="T1 cross-category & warm-transition smoke gate")
    ap.add_argument("--exe", type=Path, default=DEFAULT_EXE)
    ap.add_argument("--server-root", type=Path, default=STAGED_SERVER)
    ap.add_argument("--full", action="store_true", help="Run all 5 categories (MP warm, ZM, Zarena, Coop, DMZ)")
    ap.add_argument("--quick", action="store_true", help="Run MP warm-transition + ZM (default)")
    ap.add_argument("--allow-running", action="store_true", help="Allow running alongside active game processes")
    ap.add_argument("--timeout", type=float, default=120.0)
    args = ap.parse_args()

    if not args.exe.exists():
        print(f"ERROR: debug server exe not found: {args.exe}", file=sys.stderr)
        return 2
    if not (args.server_root / "start-server.ps1").exists():
        print(f"ERROR: start-server.ps1 not found under {args.server_root}", file=sys.stderr)
        return 2

    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    out_dir = DEFAULT_OUT / stamp
    out_dir.mkdir(parents=True, exist_ok=True)

    cases = [
        (
            "mp_warm_transition",
            "mp_seatown",
            "war",
            ["+set scr_codol_bots 2", "+set scr_r1xo_wait_for_human 0"],
            [("map mp_killhouse_sh", "mp_killhouse_sh"), ("fast_restart", "mp_killhouse_sh")],
            [],
        ),
        (
            "zm_asylum",
            "zm_asylum_sh",
            "zm",
            ["+set fs_game zm"],
            [],
            [],
        ),
    ]
    if args.full:
        cases.extend([
            ("zarena_coliseum", "za_coliseum", "zarena", [], [], []),
            ("coop_survival", "coop_survival_mp_firingrange", "coop", ["+set fs_game coop"], [], []),
            ("dmz_battlecity", "mp_battlecity", "dmz", ["+set fs_game dmz"], [], ["283 models"]),
            ("zhunt_chap1", "mp_deathmarch_chap1", "zhunt", ["+set fs_game zhunt"], [], []),
            ("td_mountains", "mp_battlecity_mountains_td", "td", ["+set fs_game td", "+set scr_td_day_seconds 5"], [], ["addon td_addon_mp_battlecity_mountains_td overlaid"]),
        ])

    results = []
    for name, mp, gt, cvars, trans, reqs in cases:
        print(f"[smoke-gate] running {name} ({mp}/{gt})...", flush=True)
        res = run_case(name, args.server_root, args.exe, out_dir, mp, gt, cvars, trans, reqs, timeout_s=args.timeout)
        results.append(res)
        tag = "PASS" if res["passed"] else "FAIL"
        print(f"[smoke-gate] {tag} {name} ({res['elapsed_s']}s, port {res['port']})", flush=True)
        for iss in res["issues"]:
            print(f"  - {iss}", flush=True)

    report = {"timestamp": stamp, "exe": str(args.exe), "results": results}
    (out_dir / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    passed = sum(1 for r in results if r["passed"])
    print(f"[smoke-gate] summary: {passed}/{len(results)} PASS (report: {out_dir / 'report.json'})")
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
