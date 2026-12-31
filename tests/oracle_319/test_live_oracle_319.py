"""Live headless MP (mp_nuked) + ZM (zm_asylum_sh) 3.19 snapshot round-trip oracle test.

Launches staged codoMP_319_debug.exe headlessly on spare port 28969 (never touching
live ports 28960/28962/28970), captures live 3.19 wire snapshots via the debug-only
`codol_dump_319_snap` RCON command, and verifies 100% clean parse against Oracle319.

SPDX-License-Identifier: AGPL-3.0-or-later
"""
import glob
import json
import os
import socket
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from oracle_319 import Oracle319

SERVER_DIR = r"D:\r1xo-dev\r1xo-server\server"
SERVER_EXE = os.path.join(SERVER_DIR, "bin", "r1xo_dedrun_debug.exe")
START_SERVER_PS1 = os.path.join(SERVER_DIR, "start-server.ps1")
PORT = 28969
RCON_PW = "r1modlocal"


def prepare_launch_args(mode, map_name):
    ps_cmd = (
        f"& '{START_SERVER_PS1}' -Mode '{mode}' -Port {PORT} -BindIp '127.0.0.1' "
        f"-Map '{map_name}' -NoMaster -Cheats -Exe '{SERVER_EXE}' -PrepareOnly"
    )
    res = subprocess.run(
        ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", ps_cmd],
        capture_output=True, text=True, check=True,
    )
    lines = [l.strip() for l in res.stdout.splitlines() if l.strip()]
    if len(lines) < 2:
        raise RuntimeError(f"start-server.ps1 -PrepareOnly failed: {res.stdout}\n{res.stderr}")
    exe = lines[0]
    rest = []
    for tok in lines[1:]:
        import shlex
        rest.extend(shlex.split(tok, posix=False))
    rest = [t[1:-1] if len(t) >= 2 and t[0] == '"' and t[-1] == '"' else t for t in rest]
    # Insert debug/test cvars right before +devmap/+map so they override start-server defaults
    extra = [
        "+set", "developer", "1",
        "+set", "developer_script", "1",
        "+set", "logfile", "2",
        "+set", "rcon_password", RCON_PW,
        "+set", "codol_319ActorAnims", "1",
    ]
    map_idx = len(rest)
    for i, tok in enumerate(rest):
        if tok in ("+devmap", "+map"):
            map_idx = i
            break
    return [exe] + rest[:map_idx] + extra + rest[map_idx:]


def rcon(cmd, timeout=2.0):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(timeout)
    pkt = b"\xff\xff\xff\xffrcon " + RCON_PW.encode() + b" " + cmd.encode() + b"\n"
    sock.sendto(pkt, ("127.0.0.1", PORT))
    chunks = []
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            sock.settimeout(max(0.05, deadline - time.time()))
            data, _ = sock.recvfrom(65535)
            chunks.append(data)
            if len(chunks) >= 8:
                break
        except (socket.timeout, ConnectionResetError, OSError):
            if chunks:
                break
            time.sleep(0.1)
    sock.close()
    text = b"".join(c[10:] if c.startswith(b"\xff\xff\xff\xffprint\n") else c for c in chunks)
    return text.decode("latin1", errors="replace")


def wait_for_map(expected_map, timeout=45.0):
    import re
    pat = re.compile(rf"map\s*:\s*{re.escape(expected_map)}\b")
    deadline = time.time() + timeout
    while time.time() < deadline:
        out = rcon("status", timeout=0.6)
        if pat.search(out):
            return out
        time.sleep(0.5)
    raise RuntimeError(f"Timed out waiting for map {expected_map} on port {PORT}")


def dump_and_verify(map_name, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    meta_path = os.path.join(out_dir, "live_meta.json")
    out_posix = out_dir.replace("\\", "/")
    resp = rcon(f'codol_dump_319_snap "{out_posix}"', timeout=2.0)
    deadline = time.time() + 10.0
    while not os.path.exists(meta_path) and time.time() < deadline:
        time.sleep(0.25)
    if not os.path.exists(meta_path):
        raise RuntimeError(f"codol_dump_319_snap did not produce {meta_path} on {map_name}; rcon={resp!r}")

    meta = json.load(open(meta_path, "r", encoding="utf-8"))
    base_raw = open(os.path.join(out_dir, "live_baseline.bin"), "rb").read()
    full_raw = open(os.path.join(out_dir, "live_full.bin"), "rb").read()

    oracle = Oracle319(map_center=tuple(meta["center"]))
    m_base = oracle.parse_server_message(base_raw, msg_seq=1)
    assert len(m_base["snapshots"]) == 1
    assert m_base["snapshots"][0]["snap_flags"] == 8

    m_full = oracle.parse_server_message(full_raw, msg_seq=2)
    assert len(m_full["snapshots"]) == 1
    s_full = m_full["snapshots"][0]
    assert len(s_full["entities"]) == meta["nentities"], (
        f"{map_name}: decoded {len(s_full['entities'])} ents != expected {meta['nentities']}"
    )
    assert len(s_full["clients"]) == meta["nclients"], (
        f"{map_name}: decoded {len(s_full['clients'])} clients != expected {meta['nclients']}"
    )
    print(
        f"PASS live {map_name}: base={m_base['bytes_read']}B full={m_full['bytes_read']}B "
        f"ents={len(s_full['entities'])} actors={len(s_full['actors'])} "
        f"anims={len(s_full['anims'])} clients={len(s_full['clients'])} exact EOF"
    )
    return meta


def run_mode_test(mode, map_name, out_dir):
    args = prepare_launch_args(mode, map_name)
    env = os.environ.copy()
    env["CODOL_NO_ERROR_BOX"] = "1"
    env["CODOL_ASSERT_FATAL"] = "0"
    flags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    proc = subprocess.Popen(args, cwd=os.path.join(SERVER_DIR, "bin"), env=env, creationflags=flags)
    try:
        wait_for_map(map_name, timeout=60.0)
        time.sleep(2.5)  # allow entities/bots/actors to settle
        dump_and_verify(map_name, out_dir)
        spec_out = rcon("codol_spec_report", timeout=1.5)
        print(f"--- codol_spec_report ({map_name}) ---")
        print(spec_out.strip())
        assert "No engine spec violations recorded." in spec_out, (
            f"Expected 0 spec violations on {map_name}, got:\n{spec_out}"
        )
        # Verify clean fast_restart & map_restart with zero allocator canary errors or spec violations
        rcon("fast_restart", timeout=1.0)
        time.sleep(1.5)
        wait_for_map(map_name, timeout=30.0)
        rcon("map_restart", timeout=1.0)
        time.sleep(2.0)
        wait_for_map(map_name, timeout=30.0)
        spec_after = rcon("codol_spec_report", timeout=1.5)
        for forbidden in ("[WIRE]", "[SCRIPT]", "[MEM]", "[ENTITY]", "[ASSET]", "[WEAPON]"):
            assert forbidden not in spec_after, (
                f"Unexpected {forbidden} spec violation after restarts on {map_name}:\n{spec_after}"
            )
        print(f"PASS {map_name}: fast_restart + map_restart clean, 0 wire/script/mem/entity/asset/weapon spec violations")
        rcon("quit", timeout=1.0)
        try:
            proc.wait(timeout=10.0)
        except subprocess.TimeoutExpired:
            proc.terminate()
            proc.wait(timeout=5.0)
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=5.0)
            except subprocess.TimeoutExpired:
                proc.kill()


def main():
    if not os.path.exists(SERVER_EXE):
        raise RuntimeError(f"Missing debug server binary: {SERVER_EXE}")

    existing_dmps = set(glob.glob(os.path.join(SERVER_DIR, "**", "codol_crash_*.dmp"), recursive=True))
    with tempfile.TemporaryDirectory() as tmp:
        run_mode_test("mp", "mp_nuked", os.path.join(tmp, "mp_nuked"))
        run_mode_test("zm", "zm_asylum_sh", os.path.join(tmp, "zm_asylum_sh"))

    new_dmps = set(glob.glob(os.path.join(SERVER_DIR, "**", "codol_crash_*.dmp"), recursive=True)) - existing_dmps
    if new_dmps:
        raise RuntimeError(f"Unexpected crash dumps generated: {new_dmps}")
    print("PASS live_oracle_319: 0 crashes, 0 crash dumps")


if __name__ == "__main__":
    main()
