"""First-pass alignment of QA 3.3.3.3 weapon assets (0xE28-byte struct) to 1.1.1.13 ones (0xBFC).

Both builds ship many of the same guns. For every 1.1.1.13 4-byte field this tool finds the QA offset whose
value agrees across the most shared guns, ignoring values that carry no signal (0, -1, 1.0f and stream
back-references). It is evidence for the QA -> 1.1.1.13 weapon field map, not the map itself: equal values in
unrelated fields produce false matches, so results must be cut into anchored runs (pointer fields from QA's
loader sub_4915B0 and the server's replay_weapon table) and checked against how the QA client reads them.

Zone images come from tools/codol_qa_fastfile.py:
  QA common_mp.ff (version 423) and 1.1.1.13 common_gametype_mp.ff (version 334).
Pairing: 1.1.1.13 internal name `acr_mp` <-> QA display string `SF_WEAPON_ACR_MP_NAME` (QA's internal name is a
back-reference that needs a full zone replay to resolve).

Usage: uv run --with numpy python -I tools/codol_qa_weapon_align.py <qa common_mp.zone> <c1 common_gametype_mp.zone>
"""
import re
import struct
import sys

import numpy as np

QA_SIZE, C1_SIZE = 0xE28, 0xBFC


def assets(path):
    data = open(path, 'rb').read()
    u32 = lambda o: struct.unpack_from('<I', data, o)[0]
    strings, count = u32(0x28), u32(0x30)
    pos = 0x38 + 4 * strings
    for i in range(strings):
        if u32(0x38 + 4 * i) == 0xFFFFFFFF:
            pos = data.index(b'\0', pos) + 1
    for i in range(count):
        kind, offset, _, extent = struct.unpack_from('<4I', data, pos + 16 * i)
        yield kind, data[offset + 0x28:offset + 0x28 + extent]


def weapons(path, size):
    for kind, data in assets(path):
        if kind == 28 and len(data) > size:
            strings = [m.decode() for m in re.findall(rb'[\x20-\x7e]{4,}', data[size:size + 4000])]
            if strings:
                yield strings[0], data[:size]


def trivial(v):
    block = v >> 28
    return (v == 0) | (v == 0xFFFFFFFF) | (v == 0x3F800000) | ((block >= 1) & (block <= 7) & ((v & 0x0FFFFFFF) < 0x800000))


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    qa = {name: data for name, data in weapons(sys.argv[1], QA_SIZE) if name.startswith('SF_WEAPON_')}
    pairs = [(name, data, qa['SF_WEAPON_%s_NAME' % name.upper()])
             for name, data in weapons(sys.argv[2], C1_SIZE) if 'SF_WEAPON_%s_NAME' % name.upper() in qa]
    print('# %d shared guns: %s' % (len(pairs), ' '.join(p[0] for p in pairs)))
    c1 = np.array([np.frombuffer(c, dtype='<u4') for _, c, _ in pairs])
    q = np.array([np.frombuffer(x, dtype='<u4') for _, _, x in pairs])
    print('# c1_offset\tqa_offset\tagree\tinformative')
    for word in range(c1.shape[1]):
        column = c1[:, word]
        signal = ~trivial(column)
        if signal.sum() < 3:
            continue
        score = ((q == column[:, None]) & signal[:, None]).sum(0)
        best = int(score.argmax())
        if score[best] >= max(3, 0.6 * signal.sum()):
            print('%#05x\t%#05x\t%d\t%d' % (4 * word, 4 * best, score[best], signal.sum()))


if __name__ == '__main__':
    main()
