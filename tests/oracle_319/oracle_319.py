"""Standalone CoD Online 3.19.26.22 (build 1649370) wire decoder oracle.

Derived strictly from retail cod319_1649370_unpacked.exe disassembly:
  - CL_ParseServerMessage : sub_473A50 (svc 0=snap, 1=cmd, 2=bincmd, 3=gamestate, 5=EOF)
  - CL_ParseGamestate     : sub_473260 / sub_472D80 / sub_472C70
  - CL_ParseSnapshot      : sub_471E90
  - MSG_ReadDeltaPS       : sub_671D80 (246 fields @0xDA8520, 17-bit stats, clips/weapons/reserves, 13 tail gates)
  - MSG_ReadDeltaHudElems : sub_671B60 (42 fields @0xDA9138)
  - CL_ParseAnimCommands  : sub_471D80 / sub_671650 / sub_671700 / sub_66F9E0 / sub_6715D0 / sub_6714D0 / sub_671550 / sub_671460
  - CL_ParsePacketActors  : sub_471980 (24 fields @0xDA63E8, default @0xDA9920)
  - CL_ParsePacketEntities: sub_471010 / sub_671170 (24 slots @0xDA9330, 63 fields each)
  - CL_ParsePacketClients : sub_471560 (87 fields @0xDA8078)
  - MSG_ReadGlass         : sub_4475F0
  - MSG_ReadDeltaField    : sub_6701D0 (185 event_bits @0xDA93F0, ANGLE_STEPS @0xE56D5C)

SPDX-License-Identifier: AGPL-3.0-or-later
"""
import json
import math
import os
import struct
import zlib

U32 = 0xFFFFFFFF
ANGLE_UNIT = 360.0 / 65536.0
BLEND_SMALL = (0.0, 0.30000001192092896, 0.4000000059604645, 0.5)

_TABLES_CACHE = None


class ParseError(Exception):
    """Raised on any wire framing, range, bit-alignment, or truncation error."""


def load_tables(path=None):
    global _TABLES_CACHE
    if path is None and _TABLES_CACHE is not None:
        return _TABLES_CACHE
    if path is None:
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "netfields_319.json")
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    if path == os.path.join(os.path.dirname(os.path.abspath(__file__)), "netfields_319.json"):
        _TABLES_CACHE = data
    return data


def f2u(f):
    return struct.unpack("<I", struct.pack("<f", f))[0]


def u2f(u):
    return struct.unpack("<f", struct.pack("<I", u & U32))[0]


def fistp_round(x):
    """x87 fistp round-to-nearest-even (matches 3.19 sub_66FC40 / sub_66FCF0)."""
    if math.isnan(x) or math.isinf(x):
        return 0
    base = math.floor(x)
    part = x - base
    if part > 0.5 or (part == 0.5 and (int(base) & 1) != 0):
        return int(base) + 1
    return int(base)


def c_int(f):
    if math.isnan(f) or math.isinf(f):
        return 0
    return int(f)


def bitlen_for(n):
    return n.bit_length()


class BitReader319:
    """Exact replica of retail 3.19 msg_t reader (sub_447190, sub_66EC30, sub_66ED70, sub_66E760).

    Note: readcount (whole-byte cursor) and bit (sub-byte cursor) are independent,
    matching the IW-engine / CoDOL msg_t interleaving model.
    """

    def __init__(self, data):
        self.data = bytes(data)
        self.cursize = len(self.data)
        self.rc = 0
        self.bit = 0
        self.overflow = False
        self.last_entity = -1
        self.last_time = -99999

    def _fail(self, reason):
        self.overflow = True
        raise ParseError(f"BitReader319 overflow/error at rc={self.rc}/{self.cursize} bit={self.bit}: {reason}")

    def readbit(self):
        if self.overflow:
            return -1
        b = self.bit & 7
        if b == 0:
            if self.rc >= self.cursize:
                self._fail("readbit past end")
            self.bit = 8 * self.rc
            self.rc += 1
        byte_idx = self.bit >> 3
        v = (self.data[byte_idx] >> (self.bit & 7)) & 1
        self.bit += 1
        return v

    def bits(self, n):
        if n == 0:
            return 0
        if n == 32:
            return self.ulong()
        if n < 0 or n > 32:
            self._fail(f"invalid bit count {n}")
        val = 0
        got = 0
        rem = n
        b = self.bit & 7
        if b != 0:
            byte_idx = self.bit >> 3
            val = self.data[byte_idx] >> b
            avail = 8 - b
            if rem <= avail:
                self.bit += rem
                return val & ((1 << n) - 1)
            got = avail
            rem -= avail
        self.bit = rem + 8 * self.rc
        while rem > 0:
            if self.rc >= self.cursize:
                self._fail(f"readbits({n}) past end")
            val |= self.data[self.rc] << got
            self.rc += 1
            got += 8
            rem -= 8
        return val & ((1 << n) - 1)

    def byte(self):
        if self.rc >= self.cursize:
            self._fail("readbyte past end")
        v = self.data[self.rc]
        self.rc += 1
        return v

    def short(self):
        if self.rc + 2 > self.cursize:
            self._fail("readshort past end")
        v = struct.unpack_from("<h", self.data, self.rc)[0]
        self.rc += 2
        return v

    def ushort(self):
        if self.rc + 2 > self.cursize:
            self._fail("readushort past end")
        v = struct.unpack_from("<H", self.data, self.rc)[0]
        self.rc += 2
        return v

    def long(self):
        if self.rc + 4 > self.cursize:
            self._fail("readlong past end")
        v = struct.unpack_from("<i", self.data, self.rc)[0]
        self.rc += 4
        return v

    def ulong(self):
        if self.rc + 4 > self.cursize:
            self._fail("readulong past end")
        v = struct.unpack_from("<I", self.data, self.rc)[0]
        self.rc += 4
        return v

    def read_bytes(self, n):
        if self.rc + n > self.cursize:
            self._fail(f"read_bytes({n}) past end")
        out = self.data[self.rc:self.rc + n]
        self.rc += n
        return out

    def read_string(self, max_len=1024):
        out = bytearray()
        while True:
            if self.rc >= self.cursize:
                self._fail("read_string past end")
            c = self.data[self.rc]
            self.rc += 1
            if c == 0:
                break
            if c == 37:
                c = 46
            if len(out) < max_len - 1:
                out.append(39 if c == 0x92 else c)
        return out.decode("latin1")


class Oracle319:
    """Self-checking retail 3.19.26.22 server message / snapshot / gamestate decoder."""

    def __init__(self, map_center=(0.0, 0.0, 0.0), tables=None):
        self.t = tables if tables is not None else load_tables()
        self.center = tuple(float(x) for x in map_center)
        self.angle_steps = self.t["angle_steps"]
        self.event_bits = self.t["event_bits"]
        self.ps_fields = self.t["playerState"]
        self.obj_fields = self.t["objective"]
        self.hud_fields = self.t["hudelem"]
        self.client_fields = self.t["clients"]
        self.actor_fields = self.t["actors"]
        self.actor_default = self._unpack_actor_default(bytes(self.t["actor_default_bytes"]))
        self.ent_slots = [slot["fields"] for slot in self.t["entity_slots"]]
        self.baseline = None
        self.snapshots = {}       # msg_seq -> parsed snapshot dict
        self.msg_seq = 0
        self.anim_table = [0] * 256
        self.anim_table_width = 0

    def _unpack_actor_default(self, raw88):
        out = {}
        for off, _bits, _h0, _h1 in self.actor_fields:
            if off + 4 <= len(raw88):
                out[off] = struct.unpack_from("<I", raw88, off)[0]
            else:
                out[off] = 0
        return out

    def event_param_bits(self, ev):
        if ev < 0 or ev >= len(self.event_bits):
            raise ParseError(f"event ID {ev} out of range (max {len(self.event_bits) - 1})")
        return self.event_bits[ev]

    # ------------------------------------------------------------ field codecs
    def read_field(self, m, field, to, frm, time, no_xor_from=False, event_idx=0):
        off, bits, _h0, _h1 = field
        fv = 0 if no_xor_from else frm.get(off, 0)
        ff = u2f(fv)

        def put(v):
            to[off] = v & U32

        def put_f(x):
            to[off] = f2u(x)

        def xor_bits(n):
            neg = n < 0
            n = abs(n)
            v = m.bits(n & 7) if (n & 7) else 0
            shift = n & 7
            while shift < n:
                v |= m.byte() << shift
                shift += 8
            mask = U32 if n == 32 else (1 << n) - 1
            r = (fv & mask) ^ v
            if neg and (r & (1 << (n - 1))):
                r |= (~mask) & U32
            return r

        def float13(base_bias=4096, low_bits=5):
            v = m.bits(low_bits) + (m.byte() << low_bits)
            return float(((v ^ (c_int(ff) + base_bias)) - base_bias))

        def angle():
            v9 = ff * 182.04444885253906 + 0.5
            if m.readbit() == 1:
                sign = -1 if m.readbit() else 1
                step = self.angle_steps[m.bits(3)]
                s16 = ((c_int(v9 - 0.4999999990686774) + sign * step) + 0x8000) % 0x10000 - 0x8000
                return s16 * ANGLE_UNIT
            if m.readbit():
                sign = -1 if m.readbit() else 1
                s16 = ((c_int(v9 - 0.4999999990686774) + sign * m.bits(12)) + 0x8000) % 0x10000 - 0x8000
                return s16 * ANGLE_UNIT
            return m.short() * ANGLE_UNIT

        def origin(axis):
            if m.readbit():
                c = fistp_round(self.center[axis] + 9.313225746154785e-10)
                old_i = fistp_round(ff + 9.313225746154785e-10)
                return float((m.bits(16) ^ ((old_i - c + 0x8000) & 0xFFFF)) + c - 0x8000)
            return float(m.bits(7) - 64) + ff

        if bits == 0 or bits in (-64, -63, -62):
            if not m.readbit():
                put(m.readbit() << 31)
            elif not m.readbit():
                put_f(float13())
            else:
                put(m.ulong() ^ fv)
        elif bits == -89:
            if not m.readbit():
                put_f(float13())
            else:
                put(m.ulong() ^ fv)
        elif bits in (-88, -61, -60, -59):
            put(m.ulong() ^ fv)
        elif bits == -99:
            if m.readbit():
                if m.readbit():
                    put(m.ulong() ^ fv)
                else:
                    put_f(float13(2048, 4))
            else:
                put(0)
        elif bits in (-100, -79):
            put_f(angle())
        elif bits == -102:
            put(m.bits(31) if m.readbit() == 1 else fv ^ (1 << m.bits(5)))
        elif bits == -98:
            put(m.bits(30) if m.readbit() == 1 else fv ^ (1 << m.bits(5)))
        elif bits in (-97, -74, -72, -70):
            put((time - m.bits(8)) if m.readbit() == 0 else m.ulong())
        elif bits == -96:
            if m.readbit() == 1:
                put(2046)
            elif m.readbit() == 1:
                put(0)
            else:
                lo = m.bits(3)
                put(lo | (m.byte() << 3))
        elif bits == -94:
            if m.readbit() == 0:
                t = frm.get(off, 0) if not no_xor_from else 0
                to[off] = t
                n = self.event_param_bits(t)
                to[off + 4] = m.bits(n) if n else 0
            else:
                t = m.byte()
                to[off] = t
                n = self.event_param_bits(t)
                if n == 0:
                    to[off + 4] = 0
                elif m.readbit():
                    to[off + 4] = m.bits(n)
                else:
                    to[off + 4] = frm.get(off + 4, 0) & ((1 << n) - 1 if n < 32 else U32)
        elif bits == -93:
            n = self.event_param_bits(event_idx)
            put(m.bits(n) if n else 0)
        elif bits in (-92, -83):
            put_f(origin(0))
        elif bits in (-91, -82):
            put_f(origin(1))
        elif bits in (-90, -81):
            put_f(origin(2))
        elif bits == -87:
            put_f(m.short() * ANGLE_UNIT)
        elif bits == -86:
            put_f(m.bits(6) / 10.0)
        elif bits == -85:
            if m.readbit():
                rgb = fv & 0xFFFFFF
                a = 0xFF if ((fv >> 24) & 0xFF) == 0 else 0
                put(rgb | (a << 24))
            else:
                if m.readbit():
                    rgb = fv & 0xFFFFFF
                elif m.readbit():
                    r, g, b = m.byte(), m.byte(), m.byte()
                    rgb = r | (g << 8) | (b << 16)
                else:
                    m.bits(3)
                    rgb = 0
                a5 = m.bits(5)
                put(rgb | ((0xFF if a5 == 31 else (a5 * 8) & 0xFF) << 24))
        elif bits == -84:
            put(m.bits(7))
        elif bits == -77:
            put(m.byte())
        elif bits == -76:
            put((fv + m.bits(5) - 16) if m.readbit() == 1 else xor_bits(-8))
        elif bits == -75:
            put((fv + m.bits(3) + 1) if m.readbit() == 1 else xor_bits(8))
        elif bits in (-80, -78, -73, -71):
            put(m.ulong())
        elif bits == -69:
            if not m.readbit():
                put(time)
            elif not m.readbit():
                put(time - 50 * m.bits(3))
            elif m.readbit():
                put(m.ulong())
            else:
                put(time - 50 * m.bits(8))
        elif bits == -65:
            put(100 * m.bits(10))
        elif bits == -58:
            if m.readbit():
                put(m.ulong())
            else:
                put_f(m.bits(2) * (20.0 / 65536.0) - 10.0)
        elif bits == -57:
            put(m.readbit())
        elif bits == -56:
            lo, hi = fv & 0xFFFF, fv >> 16
            if m.readbit():
                lo ^= m.bits(10)
            if m.readbit():
                hi ^= m.bits(10)
            put(lo | (hi << 16))
        elif bits == -55:
            v = fv
            if m.readbit() == 1:
                v = (v & ~0x7F) | m.bits(4) | (m.bits(3) << 4)
            if m.readbit() == 1:
                v = (v & ~0x1F80) | (m.readbit() << 12) | (m.bits(5) << 7)
            put(v)
        elif bits == -101:
            if m.readbit():
                put(m.bits(6))
        elif bits < -32:
            raise ParseError(f"unhandled field code {bits} at offset {off}")
        else:
            put(xor_bits(bits) if m.readbit() else 0)

    def gap(self, m, mode):
        if mode == 1:
            n = 0
            while True:
                n += 1
                if m.readbit():
                    return n
        if m.readbit():
            return 1
        total = 1
        top = (1 << mode) - 1
        v = m.bits(mode)
        while v == top:
            total += top
            v = m.bits(mode)
        return total + v

    def delta_struct(self, m, table, frm, time, mode):
        to = dict(frm)
        if not m.readbit():
            return to
        last = m.bits(bitlen_for(len(table)))
        if last > len(table):
            raise ParseError(f"delta_struct lastChanged {last} > {len(table)}")
        if last != -1:
            i = -1
            while True:
                i += self.gap(m, mode)
                if i < 0 or i >= len(table):
                    raise ParseError(f"delta_struct field index {i} out of range (len={len(table)})")
                self.read_field(m, table[i], to, frm, time)
                if i == last:
                    break
        for k in range(last):
            if table[k][2] == 2:
                self.read_field(m, table[k], to, frm, time)
        return to

    # ------------------------------------------------------------- playerState
    def parse_hudelems(self, m, frm_list, time):
        count = m.bits(5)
        if count >= 32:
            raise ParseError(f"hudelem count {count} >= 32")
        out = []
        for idx in range(count):
            frm = frm_list[idx] if idx < len(frm_list) else {}
            to = dict(frm)
            lc_raw = m.bits(6)
            if lc_raw > 0:
                last = lc_raw - 1
                if last >= len(self.hud_fields):
                    raise ParseError(f"hudelem lastChanged {last} >= {len(self.hud_fields)}")
                i = -1
                while True:
                    i += self.gap(m, 3)
                    if i >= len(self.hud_fields):
                        raise ParseError(f"hudelem field index {i} >= {len(self.hud_fields)}")
                    self.read_field(m, self.hud_fields[i], to, frm, time)
                    if i >= last:
                        break
            out.append(to)
        return out

    def parse_playerstate(self, m, frm, time):
        table = self.ps_fields
        to = dict(frm)
        predicted = m.readbit() > 0
        count = m.bits(bitlen_for(len(table) + 1))  # 8 bits for 246 fields
        if count > len(table) + 1:
            raise ParseError(f"ps changed count {count} > {len(table) + 1}")
        if count > 0:
            i = -1
            while True:
                i += self.gap(m, 4)
                if i >= len(table):
                    raise ParseError(f"ps field index {i} >= {len(table)}")
                f = table[i]
                self.read_field(m, f, to, frm, time, no_xor_from=(predicted and f[2] == 3))
                if i >= count - 1:
                    break
            for k in range(count - 1):
                if table[k][2] == 2:
                    self.read_field(m, table[k], to, frm, time)

        # Stats gate: 17-bit mask (bits 0..2 short, bit 3 byte, bits 4..16 short)
        stats = dict(frm.get("_stats", {}))
        if m.readbit():
            mask = m.bits(17)
            for b in range(3):
                if mask & (1 << b):
                    stats[b] = m.short()
            if mask & 8:
                stats[3] = m.byte()
            for b in range(4, 17):
                if mask & (1 << b):
                    stats[b] = m.short()
        to["_stats"] = stats

        # Clips loop
        clips = dict(frm.get("_clips", {}))
        while m.readbit():
            slot = m.bits(4)
            weap = m.bits(11)
            h0 = m.bits(9) if m.readbit() else None
            h1 = m.bits(9) if m.readbit() else None
            clips[slot] = (weap, h0, h1)
        to["_clips"] = clips

        # Weapons gate (15 slots)
        weapons = dict(frm.get("_weapons", {}))
        if m.readbit():
            for slot in range(15):
                if not m.readbit():
                    continue
                idx = m.bits(11) if m.readbit() else None
                flags = 0
                for bit in range(5):
                    if m.readbit():
                        flags |= (1 << bit)
                val12 = m.bits(12)
                weapons[slot] = (idx, flags, val12)
        to["_weapons"] = weapons

        # Reserves loop
        reserves = dict(frm.get("_reserves", {}))
        while m.readbit():
            slot = m.bits(4)
            weap = m.bits(11)
            ammo = m.bits(12)
            reserves[slot] = (weap, ammo)
        to["_reserves"] = reserves

        # 7 pre-objective tail gates (gate 1 = 7-slot Zarena skill block @ ps+14560..14615)
        for gate_idx in range(7):
            if m.readbit():
                if gate_idx == 1:
                    skills = list(frm.get("_zarena_skills", [(0, 0)] * 7))
                    for s_idx in range(7):
                        if not m.readbit():
                            continue
                        sid, sflags = skills[s_idx]
                        if m.readbit():
                            sid = m.short()
                        if m.readbit():
                            sflags = m.bits(28) & 0x0FFFFFFF
                        skills[s_idx] = (sid, sflags)
                    to["_zarena_skills"] = skills
                else:
                    raise ParseError(f"unsupported non-zero playerState pre-objective tail gate {gate_idx}")

        # Gate 7: objectives (32 slots, 3-bit state + 9-field delta_struct)
        if m.readbit():
            objs = frm.get("_objectives", [{} for _ in range(32)])
            new_objs = []
            for k in range(32):
                st = m.bits(3)
                d = self.delta_struct(m, self.obj_fields, objs[k], time, 1)
                d["_state"] = st
                new_objs.append(d)
            to["_objectives"] = new_objs

        # Gate 8: HUD elements (archival + current)
        if m.readbit():
            to["_hud_archival"] = self.parse_hudelems(m, frm.get("_hud_archival", []), time)
            to["_hud_current"] = self.parse_hudelems(m, frm.get("_hud_current", []), time)

        # Gates 9..12: 4 trailing gates
        if m.readbit():
            while True:
                _slot = m.bits(5)
                _val = m.bits(16)
                if not m.readbit():
                    break
        if m.readbit():
            while True:
                _slot = m.bits(5)
                _a = m.bits(4)
                _b = m.bits(4)
                _c = m.bits(12)
                _d = m.bits(11)
                if not m.readbit():
                    break
        if m.readbit():
            while True:
                _slot = m.bits(3)
                _a = m.bits(4)
                _b = m.bits(4)
                _c = m.bits(12)
                if not m.readbit():
                    break
        if m.readbit():
            while True:
                _slot = m.bits(4)
                _v = m.bits(13)
                if not m.readbit():
                    break

        return to

    # --------------------------------------------------- actor anim commands
    def _anim_read_weight(self, m):
        if m.readbit():
            if m.readbit():
                lo, hi = 1.0, 5.0
            else:
                lo, hi = 0.0, 1.0
            return (m.bits(5) / 31.0) * (hi - lo) + lo
        return 1.0 if m.readbit() else 0.0

    def _anim_read_blend(self, m):
        if not m.readbit():
            return 0.2
        if not m.readbit():
            return 0.1
        if m.readbit():
            return BLEND_SMALL[m.bits(2)]
        return m.bits(3) * 0.1 + 0.6

    def _anim_read_rate(self, m):
        if not m.readbit():
            return 1.0
        if m.readbit():
            lo, hi = 2.0, 5.0
        else:
            lo, hi = 0.0, 2.0
        return (m.bits(5) / 31.0) * (hi - lo) + lo

    def _anim_read_fraction(self, m):
        v = m.bits(5) / 31.0
        if abs(v - 1.0) < (1.0 / 31.0):
            return 0.99
        return v

    def _anim_read_time(self, m, server_time):
        if not m.readbit():
            return server_time - m.bits(8)
        return m.long()

    def _anim_read_cmd_code(self, m):
        if m.readbit():
            return m.bits(2) + 1
        if m.readbit():
            return m.bits(2) + 5
        if m.readbit():
            return m.bits(2) + 9
        return m.bits(2) + 13

    def parse_anim_commands(self, m, old_anims, server_time):
        m.last_entity = -1
        m.last_time = -99999
        # sub_671650
        if not m.readbit():
            return []
        if m.readbit():
            nt = m.byte()
            self.anim_table = [0] * 256
            for i in range(nt):
                self.anim_table[i] = m.bits(12)
            if nt <= 1:
                self.anim_table_width = 0
            else:
                self.anim_table_width = (nt - 1).bit_length()
        delta_bits = (len(old_anims) - 1).bit_length() if old_anims else 0
        out = []
        while True:
            if m.readbit():
                # copy from delta snapshot
                idx = m.bits(delta_bits) if delta_bits else 0
                if idx >= len(old_anims):
                    raise ParseError(f"anim delta copy index {idx} >= {len(old_anims)}")
                out.append(dict(old_anims[idx]))
                continue
            # sub_671700: read prefixes (3=entity, 4=time) until a real command or 5=end
            rec = None
            while True:
                code = self._anim_read_cmd_code(m)
                if code == 3:
                    m.last_entity = m.bits(11)
                    continue
                if code == 4:
                    m.last_time = self._anim_read_time(m, server_time)
                    continue
                if code in (1, 2):
                    arg2 = m.bits(2)
                    idx = m.bits(self.anim_table_width) if self.anim_table_width else 0
                    aid = self.anim_table[idx]
                    w = self._anim_read_weight(m)
                    b = self._anim_read_blend(m)
                    r = self._anim_read_rate(m)
                    rec = {"code": code, "entity": m.last_entity, "time": m.last_time,
                           "arg2": arg2, "id": aid, "weight": w, "blend": b, "rate": r}
                    break
                if code == 6:
                    w = self._anim_read_weight(m)
                    rec = {"code": 1, "entity": m.last_entity, "time": m.last_time,
                           "arg2": 0, "id": 0, "weight": w, "blend": 0.1, "rate": 1.0}
                    break
                if code == 7:
                    b = self._anim_read_blend(m)
                    rec = {"code": 11, "entity": m.last_entity, "time": m.last_time,
                           "id": 0, "blend": b, "flags": 2}
                    break
                if code == 8:
                    arg2 = m.bits(2)
                    idx1 = m.bits(self.anim_table_width) if self.anim_table_width else 0
                    idx2 = m.bits(self.anim_table_width) if self.anim_table_width else 0
                    w = self._anim_read_weight(m)
                    b = self._anim_read_blend(m)
                    r = self._anim_read_rate(m)
                    rec = {"code": 8, "entity": m.last_entity, "time": m.last_time,
                           "arg2": arg2, "id": self.anim_table[idx1], "id2": self.anim_table[idx2],
                           "weight": w, "blend": b, "rate": r}
                    break
                if code == 9:
                    b = self._anim_read_blend(m)
                    rec = {"code": 11, "entity": m.last_entity, "time": m.last_time,
                           "id": 0, "blend": b}
                    break
                if code == 10:
                    rec = {"code": 1, "entity": m.last_entity, "time": m.last_time,
                           "arg2": 1, "id": 0, "weight": 1.0, "blend": 0.0, "rate": 1.0, "flags": 2}
                    break
                if code in (11, 12):
                    idx = m.bits(self.anim_table_width) if self.anim_table_width else 0
                    b = self._anim_read_blend(m)
                    rec = {"code": code, "entity": m.last_entity, "time": m.last_time,
                           "id": self.anim_table[idx], "blend": b}
                    break
                if code == 13:
                    idx = m.bits(self.anim_table_width) if self.anim_table_width else 0
                    frac = self._anim_read_fraction(m)
                    rec = {"code": 13, "entity": m.last_entity, "time": m.last_time,
                           "id": self.anim_table[idx], "fraction": frac}
                    break
                # default (e.g. code == 5): end of list
                return out
            out.append(rec)

    # --------------------------------------------------------------- actors
    def parse_actors(self, m, old_actors, server_time):
        m.last_entity = -1
        m.last_time = -99999
        out = {}
        old_nums = sorted(old_actors.keys())
        oi = 0
        while True:
            if not m.readbit():
                break
            if m.readbit():
                m.last_entity += 1
            else:
                m.last_entity = m.bits(5)
            num = m.last_entity
            if num < 0 or num >= 32:
                raise ParseError(f"actor slot {num} out of range 0..31")
            while oi < len(old_nums) and old_nums[oi] < num:
                out[old_nums[oi]] = dict(old_actors[old_nums[oi]])
                oi += 1
            if oi < len(old_nums) and old_nums[oi] == num:
                removed = m.readbit()
                if not removed:
                    out[num] = self.delta_struct(m, self.actor_fields, old_actors[num], server_time, 3)
                oi += 1
            else:
                removed = m.readbit()
                if not removed:
                    out[num] = self.delta_struct(m, self.actor_fields, self.actor_default, server_time, 3)
        while oi < len(old_nums):
            out[old_nums[oi]] = dict(old_actors[old_nums[oi]])
            oi += 1
        return out

    # -------------------------------------------------------------- entities
    def _parse_delta_entity(self, m, server_time, frm, num):
        if m.readbit() == 1:
            return None  # removed
        if m.readbit() == 0:
            return dict(frm)  # unchanged
        reset_origin = m.readbit() != 0
        last = m.bits(6)
        if last > 63:
            raise ParseError(f"entity {num} lastChanged {last} > 63")
        to = dict(frm)
        to[0] = num
        prev = -1
        idx = self.gap(m, 3) - 1
        base_table = self.ent_slots[0]
        if idx <= 0:
            self.read_field(m, base_table[0], to, frm, server_time)
            prev = 0
            if last != 0:
                idx = self.gap(m, 3)
        etype = to.get(4, 0)
        slot_idx = etype if etype < 23 else 23
        table = self.ent_slots[slot_idx]
        if last > len(table):
            raise ParseError(f"entity {num} etype {etype} lastChanged {last} > {len(table)}")
        event_idx = (etype - 23) if etype >= 23 else 0
        if prev != last:
            while True:
                if idx < 0 or idx >= len(table):
                    raise ParseError(f"entity {num} field index {idx} out of range")
                f = table[idx]
                no_xor = (frm.get(4, 0) != etype) or (reset_origin and (-83 <= f[1] <= -78))
                self.read_field(m, f, to, frm, server_time, no_xor_from=no_xor, event_idx=event_idx)
                prev = idx
                if idx == last:
                    break
                idx += self.gap(m, 3)
                if idx > last:
                    break
        for k in range(last):
            if table[k][2] == 2:
                f = table[k]
                no_xor = (frm.get(4, 0) != etype) or (reset_origin and (-83 <= f[1] <= -78))
                self.read_field(m, f, to, frm, server_time, no_xor_from=no_xor, event_idx=event_idx)
        return to

    def parse_entities(self, m, old_entities, server_time):
        m.last_entity = -1
        m.last_time = -99999
        out = {}
        old_nums = sorted(old_entities.keys())
        oi = 0
        while True:
            if m.readbit():
                m.last_entity += 1
            elif m.readbit():
                m.last_entity = m.bits(11)
            else:
                m.last_entity += m.bits(9)
            num = m.last_entity
            if num == 2047:
                break
            if num < 0 or num >= 2047:
                raise ParseError(f"entity number {num} out of range")
            while oi < len(old_nums) and old_nums[oi] < num:
                out[old_nums[oi]] = dict(old_entities[old_nums[oi]])
                oi += 1
            if oi < len(old_nums) and old_nums[oi] == num:
                ent = self._parse_delta_entity(m, server_time, old_entities[num], num)
                if ent is not None:
                    out[num] = ent
                oi += 1
            else:
                ent = self._parse_delta_entity(m, server_time, {}, num)
                if ent is not None:
                    out[num] = ent
        while oi < len(old_nums):
            out[old_nums[oi]] = dict(old_entities[old_nums[oi]])
            oi += 1
        return out

    # --------------------------------------------------------------- clients
    def parse_clients(self, m, old_clients, server_time):
        m.last_entity = -1
        m.last_time = -99999
        out = {}
        old_nums = sorted(old_clients.keys())
        oi = 0
        while True:
            if not m.readbit():
                break
            if m.readbit():
                m.last_entity += 1
            else:
                m.last_entity = m.bits(5)
            num = m.last_entity
            if num < 0 or num >= 32:
                raise ParseError(f"client slot {num} out of range 0..31")
            while oi < len(old_nums) and old_nums[oi] < num:
                out[old_nums[oi]] = dict(old_clients[old_nums[oi]])
                oi += 1
            if oi < len(old_nums) and old_nums[oi] == num:
                removed = m.readbit()
                if not removed:
                    out[num] = self.delta_struct(m, self.client_fields, old_clients[num], server_time, 1)
                oi += 1
            else:
                removed = m.readbit()
                if not removed:
                    out[num] = self.delta_struct(m, self.client_fields, {}, server_time, 1)
        while oi < len(old_nums):
            out[old_nums[oi]] = dict(old_clients[old_nums[oi]])
            oi += 1
        return out

    # ----------------------------------------------------------------- glass
    def parse_glass(self, m):
        pieces = {}
        if not m.readbit():
            return pieces
        if m.readbit():
            while True:
                idx = m.bits(11)
                if idx > 1024:
                    raise ParseError(f"glass piece index {idx} > 1024 (client Com_Error '156 %i')")
                if idx == 1024:
                    break
                st = m.bits(2)
                if st == 2:
                    if m.readbit():
                        pieces[idx] = (st, m.byte(), m.bits(6), m.bits(6))
                    else:
                        pieces[idx] = (st, -1, 0, 0)
                else:
                    pieces[idx] = (st,)
        else:
            cnt = m.bits(11)
            for idx in range(cnt):
                st = m.bits(2)
                if st == 2:
                    if m.readbit():
                        pieces[idx] = (st, m.byte(), m.bits(6), m.bits(6))
                    else:
                        pieces[idx] = (st, -1, 0, 0)
                else:
                    pieces[idx] = (st,)
        return pieces

    # --------------------------------------------------------- CL_ParseSnapshot
    def parse_snapshot(self, m, msg_seq=None):
        if msg_seq is None:
            self.msg_seq += 1
            msg_seq = self.msg_seq
        server_time = m.ulong()
        delta_num_raw = m.byte()
        snap_flags = m.byte()
        if delta_num_raw == 0:
            delta_seq = -1
        else:
            delta_seq = msg_seq - delta_num_raw

        if delta_seq > 0:
            old = self.snapshots.get(delta_seq)
            if old is None:
                raise ParseError(f"delta snapshot references unknown seq {delta_seq} (current {msg_seq}, delta {delta_num_raw})")
        elif (snap_flags & 8) != 0:
            old = None
        else:
            old = self.baseline

        if m.readbit() <= 0:
            ps = self.parse_playerstate(m, {}, server_time)
        else:
            if old is None:
                raise ParseError("deltaPlayerState=1 with no old/baseline snapshot")
            ps = self.parse_playerstate(m, old["ps"], server_time)

        anims = self.parse_anim_commands(m, old["anims"] if old else [], server_time)
        actors = self.parse_actors(m, old["actors"] if old else {}, server_time)
        entities = self.parse_entities(m, old["entities"] if old else {}, server_time)
        clients = self.parse_clients(m, old["clients"] if old else {}, server_time)
        glass = self.parse_glass(m)

        snap = {
            "msg_seq": msg_seq,
            "server_time": server_time,
            "delta_num": delta_num_raw,
            "delta_seq": delta_seq,
            "snap_flags": snap_flags,
            "ps": ps,
            "anims": anims,
            "actors": actors,
            "entities": entities,
            "clients": clients,
            "glass": glass,
        }
        if (snap_flags & 8) != 0:
            self.baseline = snap
        self.snapshots[msg_seq] = snap
        return snap

    # -------------------------------------------------------- CL_ParseGamestate
    def parse_configstrings(self, m):
        cs = {}
        count1 = m.short()
        if count1 < 0:
            raise ParseError(f"negative configstring count {count1}")
        last = -1
        for _ in range(count1):
            idx = (last + 1) if m.readbit() else m.bits(14)
            if idx > 0x31D8:
                raise ParseError(f"configstring index {idx} > 0x31D8")
            last = idx
            cs[idx] = m.read_string(0x2000)

        count2 = m.bits(10)
        last = -1
        for _ in range(count2):
            idx = (last + 1) if m.readbit() else m.bits(14)
            if idx > 0x31D8:
                raise ParseError(f"configstring section2 index {idx} > 0x31D8")
            last = idx
            cs[idx] = f"* {m.bits(11)}"

        count3 = m.bits(11)
        last = -1
        for _ in range(count3):
            idx = (last + 1) if m.readbit() else m.bits(14)
            if idx > 0x31D8:
                raise ParseError(f"configstring section3 index {idx} > 0x31D8")
            last = idx
            v8 = m.bits(11)
            v9 = m.bits(8)
            v4 = m.bits(9) if m.readbit() else 0
            n_extra = m.bits(4)
            extras = [m.bits(14) for _ in range(n_extra)]
            cs[idx] = f"** {v8} {v9} {v4}" + ("".join(f" {x}" for x in extras))
        return cs

    def parse_gamestate(self, m):
        m.last_entity = -1
        m.last_time = -99999
        server_cmd_seq = m.long()
        str1 = m.read_string(32)
        str2 = m.read_string(32)
        time_seed = m.long()
        configstrings = {}
        while True:
            cmd = m.byte()
            if cmd == 5:
                break
            if cmd != 4:
                raise ParseError(f"unexpected sub-op {cmd} in CL_ParseGamestate (expected 4 or 5)")
            configstrings.update(self.parse_configstrings(m))
        client_num = m.ulong()
        if client_num > 0x12:
            raise ParseError(f"gamestate client_num {client_num} > 18")
        checksum_feed = m.long()
        return {
            "server_cmd_seq": server_cmd_seq,
            "str1": str1,
            "str2": str2,
            "time_seed": time_seed,
            "configstrings": configstrings,
            "client_num": client_num,
            "checksum_feed": checksum_feed,
        }

    # ---------------------------------------------------- CL_ParseServerMessage
    def parse_server_message(self, payload, has_reliable_ack=True, compressed=False, msg_seq=None):
        """Parse a complete uncompressed (or zlib-compressed) 3.19 server message."""
        if compressed:
            payload = zlib.decompress(payload)
        m = BitReader319(payload)
        reliable_ack = m.long() if has_reliable_ack else None
        commands = []
        binary_commands = []
        snapshots = []
        gamestates = []
        eof_seen = False

        while m.rc < m.cursize:
            op = m.byte()
            if op == 5:
                eof_seen = True
                break
            elif op == 0:
                snapshots.append(self.parse_snapshot(m, msg_seq=msg_seq))
            elif op == 1:
                seq = m.long()
                text = m.read_string(1024)
                commands.append((seq, text))
            elif op == 2:
                seq = m.long()
                length = m.ushort()
                if length > 0x3FC:
                    raise ParseError(f"binary server command length {length} > 1020")
                raw = m.read_bytes(length)
                binary_commands.append((seq, raw))
            elif op == 3:
                gamestates.append(self.parse_gamestate(m))
            else:
                raise ParseError(f"unknown svc op {op} at byte {m.rc - 1}/{m.cursize}")

        if not eof_seen:
            raise ParseError(f"missing svc_EOF (5) at end of message (rc={m.rc}/{m.cursize})")
        if m.rc != m.cursize:
            raise ParseError(f"trailing unread bytes after svc_EOF: {m.cursize - m.rc} bytes left")

        return {
            "reliable_ack": reliable_ack,
            "commands": commands,
            "binary_commands": binary_commands,
            "snapshots": snapshots,
            "gamestates": gamestates,
            "bytes_read": m.rc,
        }
