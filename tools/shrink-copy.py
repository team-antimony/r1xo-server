"""shrink-copy.py <server tree> <new folder> [--drop <regex> ...]: a runnable copy of the server whose data/ files are
hard links to the tree's, without the files whose data-relative path matches a --drop pattern. Nothing is deleted
anywhere: a dropped file is simply not linked. Folders the server may write into (state, home-template, tables,
overlays) are copied for real, so a run cannot change the tree. Remove the copy with Remove-Item: that only removes
the links."""
import argparse
import os
import re
import shutil

ap = argparse.ArgumentParser()
ap.add_argument('tree')
ap.add_argument('out')
ap.add_argument('--drop', action='append', default=[])
ap.add_argument('--drop-list', help='a file of data-relative paths to leave out (shrink-analyze.py writes one)')
ap.add_argument('--keep', action='append', default=[], help='a pattern that wins over --drop and --drop-list')
a = ap.parse_args()
if os.path.exists(a.out):
    raise SystemExit(a.out + ' exists')
drop = [re.compile(p, re.I) for p in a.drop]
keep = [re.compile(p, re.I) for p in a.keep]
listed = set()
if a.drop_list:
    listed = {l.strip().lower() for l in open(a.drop_list) if l.strip()}
for folder in ('bin', 'config', 'scripts'):
    shutil.copytree(os.path.join(a.tree, folder), os.path.join(a.out, folder),
                    ignore=shutil.ignore_patterns('codoMP_319_*.exe', 'rollback', '__pycache__'))
os.makedirs(os.path.join(a.out, 'tools'))
shutil.copy2(os.path.join(a.tree, 'start-server.ps1'), a.out)
shutil.copy2(os.path.join(a.tree, 'tools', 'provenance_run.py'), os.path.join(a.out, 'tools'))
data = os.path.join(a.tree, 'data')
COPY = ('state', 'home-template', 'tables', 'overlays')
linked = dropped = 0
size_linked = size_dropped = 0
for folder, dirs, files in os.walk(data):
    rel_folder = os.path.relpath(folder, data).replace(os.sep, '/')
    top = rel_folder.split('/')[0]
    if top in ('home', 'provenance'):
        dirs[:] = []
        continue
    os.makedirs(os.path.join(a.out, 'data', rel_folder), exist_ok=True)
    for name in files:
        rel = name if rel_folder == '.' else f'{rel_folder}/{name}'
        src, dst = os.path.join(folder, name), os.path.join(a.out, 'data', rel)
        size = os.path.getsize(src)
        if not any(p.search(rel) for p in keep) and (rel.lower() in listed or any(p.search(rel) for p in drop)):
            dropped += 1
            size_dropped += size
            continue
        if top in COPY or rel_folder == '.':
            shutil.copy2(src, dst)
        else:
            os.link(src, dst)
        linked += 1
        size_linked += size
print(f'kept {linked} files, {size_linked / 2**30:.2f} GB; left out {dropped} files, {size_dropped / 2**30:.2f} GB')
