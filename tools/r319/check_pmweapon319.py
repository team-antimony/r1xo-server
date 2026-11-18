"""Compile the generated 3.19 PM_Weapon with -Wall and list the functions that read a register-held variable before
writing it (a register argument or return value the IDA prototype lacks). Prints 'func reg,reg' lines.
usage: python check_pmweapon319.py <generated .c> <gcc warnings log>"""
import re, sys
text = open(sys.argv[1]).read()
func = None
hits = {}
for line in open(sys.argv[2]):
    m = re.search(r"In function '(\w+)'", line)
    if m:
        func = m.group(1)
        continue
    m = re.search(r"warning: '(\w+)' (?:is used|may be used) uninitialized", line)
    if m and func:
        hits.setdefault(func, set()).add(m.group(1))
for f, vs in sorted(hits.items()):
    m = re.search(r'\b%s\s*\([^)]*\)\s*\n\{(.*?)\n\}\n' % f, text, re.S)
    if not m:
        continue
    regs = []
    for v in sorted(vs):
        d = re.search(r'\b%s;\s*//\s*(e[a-d]x|e[sd]i|ebx|ebp)\b' % v, m.group(1))
        if d:
            regs.append('%s=%s' % (v, d.group(1)))
    if regs:
        print(f.replace('r319_sub_', ''), ' '.join(regs))
