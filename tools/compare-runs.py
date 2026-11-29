"""compare-runs.py <new run dir> <earlier run dir>...: verdicts, and warning or error lines the new log has that no
earlier run of the same case had. Lines that depend on the bots' random loadouts or on timing are left out."""
import csv
import glob
import os
import re
import sys

NOISE = re.compile(r'Hitch warning|CoDOL bot |selection weapon \d+ has no published|SV packet|getstatus|steam_api')
KEEP = re.compile(r'warning|error|not loaded|could not|couldn.t|missing|failed|not found|did not|crash', re.I)


def norm(line):
    return re.sub(r'\d+', '#', line.strip())


def results(folder):
    path = os.path.join(folder, 'results.tsv')
    return {r[0]: r for r in csv.reader(open(path, encoding='utf-8', errors='replace'), delimiter='\t')} \
        if os.path.exists(path) else {}


new_dir, olds = sys.argv[1], sys.argv[2:]
new = results(new_dir)
older = [(d, results(d)) for d in olds]
changed, noisy, unmatched = [], {}, []
for case, row in new.items():
    earlier = [(d, r[case]) for d, r in older if case in r]
    if not earlier:
        unmatched.append(case)
        continue
    verdicts = {r[1] for _, r in earlier}
    if row[1] not in verdicts:
        changed.append(f'{case}: {"/".join(sorted(verdicts))} -> {row[1]}  {row[5] if len(row) > 5 else ""}')
    seen = set()
    for d, _ in earlier:
        log = os.path.join(d, case + '.log')
        if os.path.exists(log):
            seen |= {norm(l) for l in open(log, encoding='utf-8', errors='replace')}
    log = os.path.join(new_dir, case + '.log')
    if os.path.exists(log):
        for line in open(log, encoding='utf-8', errors='replace'):
            if KEEP.search(line) and not NOISE.search(line) and norm(line) not in seen:
                noisy.setdefault(norm(line), (line.strip(), set()))[1].add(case)
print(f'{len(new)} cases; {sum(r[1] == "ok" for r in new.values())} ok; no earlier run for {len(unmatched)}')
print(f'verdicts unlike every earlier run: {len(changed)}')
for c in changed:
    print('   ' + c)
print(f'new warning or error lines (grouped): {len(noisy)}')
for line, cases in sorted(noisy.values(), key=lambda v: -len(v[1]))[:25]:
    print(f'   [{len(cases)} case(s), e.g. {sorted(cases)[0]}] {line[:170]}')
