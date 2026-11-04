"""Full-session CODOL decoder: reassembles fragments, follows the payload cipher by tracking
both command rings, and parses the message layers.

Usage: python -I decode_session.py <capture.pcapng> <serverPort> [--verbose]

Prints a summary of what parsed cleanly and what didn't. Snapshot (svc 0) and move (clc 0/1)
contents are not parsed; parsing stops there.
"""
import struct
import sys
import zlib
from collections import Counter

from decode_capture import packets, xor_payload
from codol_snapshot import ParseError
from codol_usercmd import UsercmdError, com_hash_key, read_move

FRAG, RELIABLE, ACK = 0x80000000, 0x40000000, 0x20000000


class Msg:
    """IW-style msg_t: byte reads advance readcount; bit reads take a fresh byte when aligned."""

    def __init__(self, data, readcount=0):
        self.data, self.rc, self.bit, self.overflow = data, readcount, 0, False

    def byte(self):
        if self.rc >= len(self.data):
            self.overflow = True
            return -1
        v = self.data[self.rc]
        self.rc += 1
        return v

    def raw(self, n):
        if self.rc + n > len(self.data):
            self.overflow = True
            return b""
        v = self.data[self.rc:self.rc + n]
        self.rc += n
        return v

    def short(self):
        b = self.raw(2)
        return struct.unpack("<h", b)[0] if b else -1

    def long(self):
        b = self.raw(4)
        return struct.unpack("<I", b)[0] if b else -1

    def string(self, maxlen=1 << 16):
        out = bytearray()
        while True:
            c = self.byte()
            if c <= 0:
                break
            if len(out) < maxlen - 1:
                out.append(c)
        return bytes(out)

    def readbit(self):
        if self.bit & 7 == 0:
            if self.rc >= len(self.data):
                self.overflow = True
                return 0
            self.bit = self.rc * 8
            self.rc += 1
        v = (self.data[self.bit >> 3] >> (self.bit & 7)) & 1
        self.bit += 1
        return v

    def bits(self, n):
        v = 0
        for i in range(n):
            v |= self.readbit() << i
        return v


def key_string(ring, index):
    s = ring.get(index & 0xFF, b"")
    return s.split(b"\0")[0]


class Session:
    def __init__(self, server_port, verbose):
        self.port, self.verbose = server_port, verbose
        self.challenge = None
        self.server_cmds = {}      # serverCommands ring (client side copy)
        self.client_cmds = {}      # client reliableCommands ring (as the server sees them)
        self.frags = {}            # (dir, seq) -> {idx: bytes}, last
        self.count = Counter()
        self.notes = []
        self.snaps = None         # set to a codol_snapshot.Snapshots to parse svc 0
        self.snap_info = []
        self.fail_shown = 0
        self.checksum_feed = None
        self.parse_moves = False
        self.extra_longs = 1      # QA writes one extra u32 after the predicted origin + serverTime
        self.last_cmd = {}
        self.move_samples = []

    def log(self, s):
        if self.verbose:
            print(s)

    # ---- server -> client -------------------------------------------------
    def server_message(self, num, seq, body):
        ack = struct.unpack_from("<I", body)[0]
        compressed, ack = ack >> 31, ack & 0x7FFFFFFF
        payload = xor_payload(body[4:], (self.challenge ^ seq) & 0xFF, key_string(self.client_cmds, ack))
        if compressed:
            try:
                payload = zlib.decompress(payload)
                self.count["svc zlib ok"] += 1
            except zlib.error:
                self.count["svc zlib FAIL"] += 1
                return
        m = Msg(payload)
        ops = []
        while not m.overflow:
            op = m.byte()
            if op == -1:
                break
            ops.append(op)
            if op == 6:
                self.count["svc EOF reached"] += 1
                break
            if op == 1:
                s = m.long()
                text = m.string(1024)
                if s > 0:
                    self.server_cmds[s & 0xFF] = text
                self.count["svc 1 serverCommand"] += 1
                self.log(f"#{num} svc1 seq={s} {text[:80]!r}")
            elif op == 2:
                s = m.long()
                n = m.raw(2)
                n = struct.unpack("<H", n)[0] if n else 0
                data = m.raw(n)
                if s > 0:
                    self.server_cmds[s & 0xFF] = b"!"
                self.count[f"svc 2 binary '{chr(data[0]) if data else '?'}'"] += 1
                self.log(f"#{num} svc2 seq={s} len={n} first={data[:1]!r}")
            elif op == 3:
                self.gamestate(num, m)
            elif op == 5:
                m.string(64)
                m.raw(0x400)
                self.count["svc 5 matchdata"] += 1
            elif op == 0:
                if self.snaps is None:
                    self.count["svc 0 snapshot (not parsed)"] += 1
                    break
                try:
                    info = self.snaps.snapshot(m, seq)
                except ParseError as e:
                    self.count["svc 0 snapshot FAIL: " + str(e).split(" ")[0] + " " + " ".join(str(e).split(" ")[1:3])] += 1
                    if self.fail_shown < 5:
                        self.fail_shown += 1
                        print(f"#{num} snapshot fail: {e}")
                    break
                nxt = m.byte()
                if nxt == 6:
                    self.count["svc 0 snapshot OK (EOF follows)"] += 1
                    self.snap_info.append(info)
                else:
                    self.count[f"svc 0 snapshot parsed but next byte {nxt}"] += 1
                    if self.fail_shown < 5:
                        self.fail_shown += 1
                        print(f"#{num} snapshot ended at byte {m.rc}/{len(m.data)}, next byte {nxt}, info {info}")
                break
            else:
                self.count[f"svc BAD op {op}"] += 1
                self.log(f"#{num} bad svc op {op} after {ops}")
                break

    def gamestate(self, num, m):
        scs = m.long()
        s1, s2 = m.string(32), m.string(32)
        checksum = m.long()
        cs = {}
        while not m.overflow:
            op = m.byte()
            if op == 6:
                break
            if op != 4:
                self.count[f"gamestate BAD inner op {op}"] += 1
                return
            idx = -1
            for _ in range(max(m.short(), 0)):
                idx = idx + 1 if m.readbit() else m.bits(13)
                cs[idx] = m.string()
            idx = -1
            for _ in range(m.bits(10)):
                idx = idx + 1 if m.readbit() else m.bits(13)
                cs[idx] = b"* %d" % m.bits(10)
            idx = -1
            for _ in range(m.bits(10)):
                idx = idx + 1 if m.readbit() else m.bits(13)
                a, b = m.bits(10), m.bits(8)
                c = m.bits(9) if m.readbit() else 0
                vals = [m.bits(14) for _ in range(m.bits(4))]
                cs[idx] = b"** %d %d %d" % (a, b, c) + b"".join(b" %d" % v for v in vals)
        client_num, feed = m.long(), m.long()
        ok = not m.overflow and 0 <= client_num <= 18
        if ok:
            self.checksum_feed = feed
        if self.snaps is not None and cs.get(16):
            try:
                self.snaps.center = tuple(float(x) for x in cs[16].split()[:3])
            except ValueError:
                pass
        self.count["svc 3 gamestate " + ("OK" if ok else "FAIL")] += 1
        self.server_cmds_base = scs
        self.notes.append(
            f"gamestate #{num}: scs={scs} strings={s1!r},{s2!r} csChecksum={checksum:#x} "
            f"configstrings={len(cs)} (max index {max(cs) if cs else None}) clientNum={client_num} "
            f"checksumFeed={feed:#x} cs3(serverId)={cs.get(3)!r} cs16={cs.get(16)!r} "
            f"numeric={sum(1 for v in cs.values() if v.startswith(b'* '))} "
            f"packed={sum(1 for v in cs.values() if v.startswith(b'** '))}")

    # ---- client -> server -------------------------------------------------
    def client_message(self, num, seq, body):
        if len(body) < 9:
            self.count["clc short"] += 1
            return
        server_id = body[0]
        sms, scs = struct.unpack_from("<II", body, 1)
        payload = xor_payload(body[9:], (server_id ^ self.challenge ^ sms) & 0xFF,
                              key_string(self.server_cmds, scs))
        m = Msg(payload)
        while not m.overflow:
            op = m.bits(3)
            if op == 2:
                s = m.long()
                text = m.string(1024)
                self.client_cmds[s & 0xFF] = text
                self.count["clc 2 reliable cmd"] += 1
                self.log(f"#{num} clc2 seq={s} {text[:80]!r}")
            elif op in (0, 1):
                if self.checksum_feed is None or not self.parse_moves:
                    self.count[f"clc {op} move (not parsed)"] += 1
                    break
                key = (com_hash_key(key_string(self.server_cmds, scs)) ^ sms ^ self.checksum_feed) & 0xFFFFFFFF
                try:
                    kinds, last, trailing = read_move(m, key, self.last_cmd, self.extra_longs)
                except UsercmdError as e:
                    self.count[f"clc move FAIL: {e}"] += 1
                    break
                nxt = m.bits(3)
                if m.overflow or nxt != 3:
                    self.count[f"clc move parsed, then op {nxt}"] += 1
                    break
                self.last_cmd = last
                for kind in kinds:
                    self.count[f"usercmd {kind}"] += 1
                self.count[f"clc {op} move OK (EOF follows)"] += 1
                self.move_samples.append((num, kinds, last.get(0), trailing))
                break
            elif op == 3:
                self.count["clc 3 EOF"] += 1
                break
            else:
                self.count[f"clc BAD op {op}"] += 1
                break

    # ---- netchan ----------------------------------------------------------
    def packet(self, num, sport, dport, data):
        to_server = dport == self.port
        if data[:4] == b"\xff\xff\xff\xff":
            text = data[4:]
            word = text.split(b" ")[0].split(b"\0")[0][:24]
            self.count[f"oob {'C->S' if to_server else 'S->C'} {word.decode('latin1')}"] += 1
            if text.startswith(b"challengeResponse"):
                self.challenge = int(text.split()[1].split(b"\0")[0])
            return
        if self.challenge is None or len(data) < 4:
            return
        hdr = struct.unpack_from("<I", data)[0]
        seq = hdr & 0x1FFFFFFF
        if hdr & FRAG:
            if hdr & ACK:
                self.count["netchan ack"] += 1
                return
            idx, last, size, length = struct.unpack_from("<BBHH", data, 4)
            self.count[f"netchan fragment size={size}"] += 1
            key = (to_server, seq)
            entry = self.frags.setdefault(key, {})
            entry[idx] = data[10:10 + length]
            if len(entry) == last + 1:
                whole = b"".join(entry[i] for i in range(last + 1))
                del self.frags[key]
                self.count["netchan reassembled"] += 1
                self.dispatch(num, to_server, seq, whole)
            return
        self.dispatch(num, to_server, seq, data[4:])

    def dispatch(self, num, to_server, seq, body):
        if to_server:
            self.client_message(num, seq, body)
        elif len(body) >= 4:
            self.server_message(num, seq, body)


def main():
    path, port = sys.argv[1], int(sys.argv[2])
    s = Session(port, "--verbose" in sys.argv)
    for num, _t, sport, dport, data in packets(path):
        s.packet(num, sport, dport, data)
    print("challenge:", s.challenge)
    for n in s.notes:
        print(n)
    for k, v in sorted(s.count.items()):
        print(f"{v:7}  {k}")


if __name__ == "__main__":
    main()
