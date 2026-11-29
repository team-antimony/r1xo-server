"""Generate src/codol/r319/codol_319_pmweapon_gen.c: 3.19.26.22's PM_Weapon (0x42B4E0) and its call tree from
Hex-Rays output (r1-mod build/pmweapon319/*.c, one function per file), made into plain C for codoMP_319.

The decompiles must be produced bottom-up (callees first, re-decompiled until stable) so every call site carries the
arguments the client passes in registers. Transformations here: calling-convention and register annotations are
dropped; every client symbol gets an r319_ prefix (no clash with the server's Com_Error, Dvar_*, ...); IDA's helper
types come from codol_319_idadefs.h; client globals become extern symbols and the functions outside the tree come
from codol_319_pmweapon_ext.h, both defined by the glue (codol_319_pmweapon_glue.c).
usage: python gen_pmweapon319.py <decompile dir> <out file>"""
import glob
import os
import re
import sys

src, out = sys.argv[1], sys.argv[2]
here = os.path.dirname(os.path.abspath(out))

# addresses Hex-Rays printed as symbols that are flag constants (defined as numbers in codol_319_idadefs.h)
CONSTANTS = {'r319_unk_1000000', 'r319_unk_2000000', 'r319_unk_2004000', 'r319_unk_4000000', 'r319_unk_7FFFFFC', 'r319_unk_8000000',
             'r319_loc_7FFFFF', 'r319_loc_800100', 'r319_loc_81000F',
             'r319_off_E5FCD0'}   # the pmove handler table: a macro over r319_handler_table in codol_319_idadefs.h
SYMBOL = r'(?:sub|dword|byte|word|flt|unk|off|qword|dbl|loc)_[0-9A-F]+'


def clean(text):
    text = re.sub(r'\b(Com_Error|Dvar_FindVar|nullsub_\d+)\b', r'r319_\1', text)
    text = re.sub(r'\b(' + SYMBOL + r')\b', r'r319_\1', text)
    text = re.sub(r'__usercall |__userpurge |__thiscall |__fastcall |__stdcall |__cdecl ', '', text)
    text = re.sub(r'@<\w+>', '', text)
    text = re.sub(r'__spoils<[^>]*>\s*', '', text)
    return text.replace('__noreturn ', '')


def merge_getter_buffers(text):
    """The protected-value getter (called through the dword_E60B78 key with (base + 16 | base + 4, buf)) writes 8
    bytes: buf is a 4-byte local and the value lands in the local right after it on the client's stack, which the
    code then reads. A compiler lays locals out its own way, so buf becomes 8 bytes and that neighbour becomes
    *(T *)(buf + 4)."""
    decl = {m.group(2): (m.group(1).strip(), int(m.group(4), 16), m.group(3))
            for m in re.finditer(r'^\s+([\w \*]+?)\s*\b(v\d+)(\[\d+\])?;\s*//.*?\[ebp-([0-9A-F]+)h\]', text, re.M)}
    bufs = set(re.findall(r'E60B78[^;]*?\)\)\(\s*[^,;]+?\+ (?:16|4)\)?,\s*(v\d+)\)', text))
    # the getter kept in a variable first: vN = (void (*)(...))(dword_E60B78 ^ ...); ... vN(base + 16, buf)
    for fn in set(re.findall(r'\b(v\d+) = \([^;]*?\)\(r319_dword_E60B78 \^', text)):
        bufs |= set(re.findall(r'\b%s\(\s*[^,;]+?\+ (?:16|4)\)?,\s*(v\d+)\)' % fn, text))
    for buf in bufs:
        if buf not in decl or decl[buf][2] != '[4]':
            continue
        where = decl[buf][1] - 4
        neighbour = [n for n, (t, off, arr) in decl.items() if off == where and not arr]
        if not neighbour:
            continue
        n = neighbour[0]
        ntype = decl[n][0]
        text = re.sub(r'(\b(?:_BYTE|char)\s+%s)\[4\];' % buf, r'\1[8];', text, count=1)
        text = re.sub(r'^\s+[\w \*]+?\s*\b%s;.*\n' % n, '', text, count=1, flags=re.M)
        text = re.sub(r'\b%s\b' % n, '(*(%s *)(%s + 4))' % (ntype, buf), text)
    return text


# register values Hex-Rays lost (check_pmweapon319.py lists them), read off the client's disassembly
FIXUPS = {
    # weapon change start: ecx = sub_423CB0's result (sub_4287E0 keeps ecx), edx = 0 (xor edx,edx at 0x423E94)
    '423CF0': [('v33 = r319_sub_423CB0(v6, a2, v4);', 'v33 = r319_sub_423CB0(v6, a2, v4); v16 = v33; v15 = 0;'),
               # not a lost register: switching to a weaponClass "pistol" gun is a quick drop. 3.19 files the machine
               # pistols (tmp, g18, pp2000) there, MW2 calls them SMGs; with bg_legacyTimings / bg_legacyAnims at 1 an
               # MW2 gun takes MW2's class (codol_319_iw4_timings.c). r1-mod legacy_anims.c does the same at 0x423DDD.
               ('if ( a2 != 0 && *(_DWORD *)(v32 + 1420) == 5 )', 'if ( a2 != 0 && CODOL_319SwitchQuickClass(a2, *(_DWORD *)(v32 + 1420) == 5) )')],
    # weapon select by buttons: edx = cmd buttons (mov edx,[esi+8] at 0x429EFC; the callees keep edx)
    '429E10': [('r319_sub_429880(v1, v5)', 'r319_sub_429880(v1, *(_DWORD *)(a1 + 8))'),
               ('r319_sub_4298B0(v1, v7)', 'r319_sub_4298B0(v1, *(_DWORD *)(a1 + 8))'),
               # not a lost register: bg_legacyAnims 1 = MW2's offhand gate (retail 0x579030 has no melee rule): an offhand
               # whose definition has +3847 (throwing knives, semtex, C4, claymores ...) may cut a melee (13-15) short.
               # r1-mod legacy_anims.c skips the same test in the client at 0x429EB3.
               ('if ( *(_BYTE *)(r319_dword_1988B50[v4] + 3847) == 0 || v3 != 13 && v3 != 14 && v3 != 15 )',
                'if ( CODOL_LegacyAnimsMode() == 1 || *(_BYTE *)(r319_dword_1988B50[v4] + 3847) == 0 || v3 != 13 && v3 != 14 && v3 != 15 )')],
    # ecx = 0 passed to sub_422370, which only reads it: the event parameter is 0
    '422670': [('v2[2 * v7 + 68] = v8;', 'v2[2 * v7 + 68] = 0;')],
    # ecx = weaponstate (+716, 0x425EFA), edx = weapon (+1016, 0x425F4C); sub_4287E0 / sub_40DF80 keep both
    '425EE0': [('v4 = *(_DWORD *)(*(_DWORD *)a2 + 716);',
                'v4 = *(_DWORD *)(*(_DWORD *)a2 + 716); v5 = v4; v6 = *(_DWORD *)(v3 + 1016);'),
               # not a lost register: bg_legacyDoubleTap 1 = MW2's switch back (retail 0x578BC0 -> sub_5777A0): the gun being
               # put away is ready at once instead of raised again; v16 = 2 lets 3.19's own loop start the idle clip.
               # r1-mod legacy_anims.c does the same at the client's 0x4260DB.
               ('    r319_sub_424470((int *)a2, *(_DWORD *)(v3 + 716), v20);',
                '    if ( CODOL_LegacyDoubleTapMode() == 1 ) { *(_DWORD *)(v3 + 1024) &= ~2u; *(_DWORD *)(v3 + 12) &= ~0x200u; '
                'for ( i = 0; i <= r319_sub_433030(v3); ++i ) { *(_DWORD *)(v3 + 28 * i + 704) = 0; *(_DWORD *)(v3 + 28 * i + 708) = 0; '
                '*(_DWORD *)(v3 + 28 * i + 716) = 0; } v16 = 2; } else\n    r319_sub_424470((int *)a2, *(_DWORD *)(v3 + 716), v20);')],
    # not a lost register: the composed-gun table r319_unk_19E30F0 is never filled here, so the base-def lookup of a
    # composed gun ('*a ...') returns 0; fall back to the gun's own def (null +3825 crashed the server, 2026-11-17)
    '423A80': [('v14 = r319_sub_431EF0(v10);', '{ v14 = r319_sub_431EF0(v10); if ( v14 == 0 ) v14 = v5; }')],
    '42C870': [('result = r319_sub_431EF0(v10);', '{ result = r319_sub_431EF0(v10); if ( result == 0 ) result = v21; }')],
    # ability value read: the client leaves the slot uninitialised when the id has no value column (stack garbage
    # as an index into ps+1448); read as 0.0 instead of from an arbitrary address
    # not a lost register: bg_legacyAnims 1 = MW2's rebolt by reload (retail 0x575C50 / 0x576850 test only the pending
    # byte); 3.19 rebolts a gun with segmentedReload or a rechamberTime only in weaponstate 12. r1-mod legacy_anims.c
    # skips the same rule in the client at 0x4237E8.
    '4237C0': [('if ( *(_BYTE *)(a3 + 3824) != 0 || *(int *)(a3 + 2108) > 0 )',
                'if ( CODOL_LegacyAnimsMode() != 1 && (*(_BYTE *)(a3 + 3824) != 0 || *(int *)(a3 + 2108) > 0) )')],
    # not a lost register: Hex-Rays types the weapon time and the reload-to-ADS time as unsigned (_DWORD), but the
    # client compares their difference signed (jg). Unsigned, "time left - iPositionReloadTransTime > 0" held for the
    # whole reload, so the server never let ADS start in the reload's last iPositionReloadTransTime ms while the
    # client did: the ADS zoom restarted on every snapshot until the reload ended (2026-11-25).
    '422A90': [('v7 == 8 && *(_DWORD *)(v2 + 704) - *(_DWORD *)(v4 + 3216) > 0',
                'v7 == 8 && (int)(*(_DWORD *)(v2 + 704) - *(_DWORD *)(v4 + 3216)) > 0'),
               ('v7 == 12 && *(_DWORD *)(v2 + 704) - *(_DWORD *)(v4 + 3216) > 0',
                'v7 == 12 && (int)(*(_DWORD *)(v2 + 704) - *(_DWORD *)(v4 + 3216)) > 0')],
    # Hex-Rays split the per-hand int[2] into "i" and "v15" and indexes it as *(&i + hand). gcc does not keep the two
    # adjacent: with akimbo the second hand's value landed on the function's saved ebx and the server crashed reading
    # ps+344 from a null pointer (2026-11-25, 2026-11-27). A stack-protector build only moved the slot out of the way.
    '42B4E0': [('int i; // [esp+10h] [ebp-1Ch]', 'int hand[2] = { 0, 0 }; // [esp+10h] [ebp-1Ch] one value per hand'),
               ('  int v15; // [esp+14h] [ebp-18h]\n', ''),
               ('v15 = 0;\n      for ( i = 0; v8 <= r319_sub_432FE0(v2); ++v8 )\n        *(&i + v8) =',
                'for ( ; v8 <= r319_sub_432FE0(v2) && v8 < 2; ++v8 )\n        hand[v8] ='),
               ('v10 = v15;\n        if ( i >= v15 )\n          v10 = i;',
                'v10 = hand[1];\n        if ( hand[0] >= hand[1] )\n          v10 = hand[0];'),
               ('*(&i + v12)', 'hand[v12 & 1]')],
    '4041C0': [('r319_sub_404100(&v3, a1);', 'if ( r319_sub_404100(&v3, a1) == 0 ) return 0.0;')],
    # the same uninitialised ability read in the weapon-time adjust (perk scale ps+1448[idx] during raise/drop): a
    # garbage idx crashed 28962 on 2026-11-18 15:39; without a value the time is left unscaled
    '4254E0': [('r319_sub_404100(&a2, 22);\n      *(float *)&a2 = *(float *)(v4 + 4 * a2 + 1448) * (double)a3;\n'
                '      a3 = (int)(*(float *)&a2 + 9.313225746154785e-10);',
                'if ( r319_sub_404100(&a2, 22) != 0 ) {\n      *(float *)&a2 = *(float *)(v4 + 4 * a2 + 1448) * (double)a3;\n'
                '      a3 = (int)(*(float *)&a2 + 9.313225746154785e-10); }')],
}

protos, bodies, inside = [], [], set()
for path in sorted(glob.glob(os.path.join(src, '*.c'))):
    text = merge_getter_buffers(clean(open(path).read()))
    for old, new in FIXUPS.get(os.path.basename(path)[:-2].upper(), []):
        if old not in text:
            sys.exit('fixup for %s no longer matches: %s' % (path, old))
        text = text.replace(old, new, 1)
    m = re.search(r'^([^\n{;]+?\b(r319_sub_[0-9A-F]+)\s*\([^)]*\))\s*\n\{', text, re.M)
    if not m:
        print('no header in', path)
        continue
    inside.add(m.group(2))
    protos.append(m.group(1).strip() + ';')
    bodies.append('/* 3.19 0x%s */\n' % os.path.basename(path)[:-2] + text.strip() + '\n')

alltext = '\n'.join(bodies)
called = set(re.findall(r'\b(r319_sub_[0-9A-F]+)\b', alltext)) - inside
globs = sorted(set(re.findall(r'\b(r319_(?:dword|byte|word|flt|unk|off|qword|dbl)_[0-9A-F]+)\b', alltext)) - CONSTANTS)
ext = open(os.path.join(here, 'codol_319_pmweapon_ext.h')).read()
missing = sorted(c for c in called if c not in ext)
ctypes = {'dword': 'int', 'byte': 'unsigned char', 'word': 'unsigned short', 'flt': 'float', 'dbl': 'double',
          'qword': 'long long', 'off': 'void *', 'unk': 'unsigned char'}
with open(out, 'w') as f:
    f.write('/* GENERATED by tools/r319/gen_pmweapon319.py from Hex-Rays output of the 3.19.26.22 client (build 1649370):\n'
            ' * PM_Weapon 0x42B4E0 and its call tree. Do not edit by hand; fix the generator or the glue.\n'
            ' * SPDX-License-Identifier: AGPL-3.0-or-later */\n'
            '#ifdef CODOL_319\n'
            '/* Hex-Rays output mixes pointers and integers freely; gcc 14 makes that an error */\n'
            '#pragma GCC diagnostic ignored "-Wincompatible-pointer-types"\n'
            '#pragma GCC diagnostic ignored "-Wint-conversion"\n'
            '#pragma GCC diagnostic ignored "-Wimplicit-function-declaration"\n'
            '#pragma GCC diagnostic ignored "-Wall"\n'
            '#pragma GCC diagnostic ignored "-Wmaybe-uninitialized"\n'
            '#pragma GCC diagnostic ignored "-Wuninitialized"\n'
            '#include "codol_319_idadefs.h"\n'
            '#include "codol_319_pmweapon_ext.h"\n\n/* client globals: codol_319_pmweapon_glue.c */\n')
    for g in globs:
        kind = g.split('_')[1]
        array = kind == 'unk' or re.search(r'\b%s\[' % g, alltext)
        f.write('extern IDA_GLOBAL_%s(%s, %s);\n' % ('ARRAY' if array else 'CELL', ctypes[kind], g))
    f.write('\n' + '\n'.join(protos) + '\n\n' + '\n'.join(bodies) + '\n#endif /* CODOL_319 */\n')
print('functions', len(inside), 'externals', len(called), 'globals', len(globs))
if missing:
    print('externals without a prototype in codol_319_pmweapon_ext.h:', missing)
