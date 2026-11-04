"""Client move (clc 0/1) decoder: usercmd delta coding as written by QA
MSG_WriteDeltaUsercmdKey (0x5A1BE0), cf. IW4 sub_570890.

Usercmd struct offsets (44 bytes in QA): +0 serverTime, +4 buttons, +8/+12/+16 angles (i16 used),
+20/+22/+24 weapon fields (u16), +26 forwardmove (s8), +27 rightmove (s8), +28 float (angle-coded),
+32 u8, +34 u16 (11 bits used), +36..+40 bytes.
"""

MARK_SAME, MARK_PARTIAL, MARK_FULL = 7, 2, 5


class UsercmdError(Exception):
    pass


def to_i32(v):
    v &= 0xFFFFFFFF
    return v - (1 << 32) if v & 0x80000000 else v


def com_hash_key(s):
    """Com_HashKey (QA 0x62D850): signed chars, at most 32, weights i + 119."""
    h = 0
    for i, c in enumerate(s[:32]):
        if c == 0:
            break
        c = c - 256 if c >= 128 else c
        h = to_i32(h + c * (i + 119))
    return to_i32(h ^ ((h ^ (h >> 10)) >> 10))


def move_class(cmd):
    def s8(v):
        return v - 256 if v >= 128 else v
    f, r = s8(cmd.get(26, 0)), s8(cmd.get(27, 0))
    c = 1 if f > 10 else 2 if f < -10 else 0
    c |= 4 if r > 10 else 8 if r < -10 else 0
    return c


VARIANT = {"flag3": 0x20000, "flag2": 0x200000, "field34": True}   # QA values


def read_usercmd(m, key, frm):
    to = dict(frm)
    if m.readbit():
        to[0] = (frm.get(0, 0) + m.byte()) & 0xFFFFFFFF
    else:
        to[0] = m.long()
    t = to[0]

    def keyed16(k, off):
        if m.readbit():
            to[off] = (m.short() ^ k) & 0xFFFF

    def keyed8(k, off):
        if m.readbit():
            to[off] = (m.byte() ^ k) & 0xFF

    def keyed_bits(k, n):
        return (m.bits(n) ^ k) & ((1 << n) - 1)

    changed = m.readbit() ^ (key & 1)
    if not changed:
        mark = m.bits(3)
        if mark != MARK_SAME:
            raise UsercmdError(f"marker {mark} after unchanged cmd")
        return to, "same"
    full = m.readbit() ^ (key & 1)
    if not full:
        k = (t ^ key) & 0xFFFFFFFF
        to[4] = (frm.get(4, 0) & ~1) | (m.readbit() ^ (k & 1))
        keyed16(k, 8)
        keyed16(k, 12)
        if m.readbit():
            to["_moveclass"] = keyed_bits(k, 4)
        mark = m.bits(3)
        if mark != MARK_PARTIAL:
            raise UsercmdError(f"marker {mark} after partial cmd")
        return to, "partial"
    bit0 = m.readbit() ^ (key & 1)
    keyed16(key, 8)
    keyed16(key, 12)
    if m.readbit():
        to["_moveclass"] = keyed_bits(key, 4)
    k = (t ^ key) & 0xFFFFFFFF
    keyed16(k, 16)
    hi = frm.get(4, 0) >> 1
    if m.readbit():
        hi = keyed_bits(k, 29)
    to[4] = (hi << 1) | bit0
    for off in (20, 24, 22):
        if m.readbit():
            to[off] = keyed_bits(k, 10)
    buttons = to[4]
    if buttons & VARIANT["flag3"]:
        for off in (36, 37, 38):
            keyed8(k, off)
    if buttons & VARIANT["flag2"]:
        for off in (39, 40):
            keyed8(k, off)
    if buttons & 4:
        keyed16(k, 28)
        if m.readbit():
            to[32] = keyed_bits(k, 8)
        if VARIANT["field34"] and m.readbit():
            to[34] = keyed_bits(k, 11)
    mark = m.bits(3)
    if mark != MARK_FULL:
        raise UsercmdError(f"marker {mark} after full cmd")
    return to, "full"


def read_move(m, key, last_cmd, extra_longs):
    """After the 3-bit clc op 0/1: u8 count, cmds, then trailing u32s. Returns (cmds, last)."""
    count = m.byte()
    if count > 32:
        raise UsercmdError(f"cmd count {count}")
    frm = last_cmd
    kinds = []
    for _ in range(count):
        frm, kind = read_usercmd(m, key, frm)
        kinds.append(kind)
    trailing = [m.long() for _ in range(4 + extra_longs)]
    return kinds, frm, trailing
