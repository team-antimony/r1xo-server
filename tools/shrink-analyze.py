"""shrink-analyze.py <server tree> <3.19 game> <provenance dir>...: which zone files under data/ were never mounted by
any of the runs, and what the rest of data/ weighs. A zone no run mounted is only a candidate: it is removed after a
test without it."""
import collections
import glob
import os
import sys

tree, game, runs = sys.argv[1], sys.argv[2], sys.argv[3:]
data = os.path.join(tree, 'data')
mounted, cases = set(), 0
for d in runs:
    for f in glob.glob(os.path.join(d, '*.prov.tsv')):
        cases += 1
        for line in open(f, encoding='utf-8', errors='replace'):
            p = line.rstrip('\n').split('\t')
            if len(p) == 6 and p[0] == 'zone':
                path = p[4].replace('\\', '/').lower()
                at = path.find('data/')
                if at >= 0:
                    mounted.add(path[at + 5:])
print(f'{cases} runs mounted {len(mounted)} different zones from data/')
maps319 = {os.path.splitext(n)[0].lower() for folder in (os.path.join(game, 'client_shipRetail', 'chinese'),
           os.path.join(data, 'cache', 'zones'), os.path.join(data, 'zones-319-maps'))
           if os.path.isdir(folder) for n in os.listdir(folder) if n.lower().endswith('.ff')}
sizes = collections.Counter()
unused = collections.defaultdict(list)
for folder, _, files in os.walk(data):
    top = os.path.relpath(folder, data).split(os.sep)[0]
    if top in ('home', 'cache', 'provenance'):
        continue
    for name in files:
        path = os.path.join(folder, name)
        rel = os.path.relpath(path, data).replace(os.sep, '/').lower()
        n = os.path.getsize(path)
        kind = os.path.splitext(name)[1].lower() if (top == 'base' or top.startswith(('base-', 'zones-'))) else ''
        sizes[top, kind] += n
        if name.lower().endswith('.ff') and rel not in mounted:
            unused[top].append((rel, n))
print('\ndata/ by folder (zone and archive folders by file type):')
for (top, kind), n in sorted(sizes.items(), key=lambda x: -x[1]):
    if n > 20 << 20:
        print(f'  {n / 2**30:6.2f} GB  {top} {kind}')
print('\nzones no run mounted:')
total = 0
for top, rows in unused.items():
    size = sum(n for _, n in rows)
    total += size
    maps = [r for r, _ in rows if os.path.basename(r).startswith(('mp_', 'zm_'))]
    in319 = [r for r in maps if os.path.splitext(os.path.basename(r))[0] in maps319]
    other = [r for r, _ in rows if r not in maps]
    print(f'  {top}: {len(rows)} files, {size / 2**30:.2f} GB ({len(maps)} map zones, {len(in319)} of them for a map '
          f'3.19 also has; {len(other)} other, e.g. {[os.path.basename(x) for x in other[:6]]})')
print(f'  total {total / 2**30:.2f} GB')
with open(os.path.join(tree, 'data', 'provenance', 'unused-zones.txt'), 'w') as f:
    f.write('\n'.join(r for rows in unused.values() for r, _ in rows) + '\n')
zm = sorted(m for m in maps319 if m.startswith('zm_') and not m.endswith(('_load', '_const')))
print('\nzombies maps 3.19 ships:', zm)
