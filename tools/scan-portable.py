"""scan-portable.py <staged folder>: paths of a developer PC in text files, files that look like player data, keys
or logs, and links that would point outside. Prints file names only, never their contents (except the matched path)."""
import os
import re
import sys

root = sys.argv[1]
TEXT = ('.ps1', '.cmd', '.bat', '.cfg', '.in', '.ini', '.json', '.txt', '.tsv', '.csv', '.md', '.py', '.info',
        '.html', '.gsc', '.xml', '.pth')
DEV = re.compile(rb'(?i)(?<![a-z0-9])[a-z]:[\\/]{1,2}(r1-|r1_|r1mod|codol|users[\\/]|atlas|call-of|cod-|msys64)'
                 rb'[^\r\n"\'<>|]{0,70}')
PRIVATE = re.compile(r'(?i)^(securitykey\.bin|server\.pem|ca\.pem|.*\.sqlite3?|.*\.log|.*\.demo|r1-mod_(stats|history|'
                     r'binds|gamebinds|servers|in|playerdata)\b.*|loginq\.dat|openid\.txt|backend_\d+\.pid|c1_keys\.bin)$')
dev, private, links, scanned = {}, [], [], 0
for folder, dirs, files in os.walk(root):
    for d in dirs:
        p = os.path.join(folder, d)
        if os.path.islink(p) or os.path.isjunction(p):
            links.append(os.path.relpath(p, root))
        if d.lower() in ('players', 'profiles', 'playerdata_backups', 'minidumps', 'logs', 'state'):
            n = sum(len(x[2]) for x in os.walk(p))
            private.append(f'folder {os.path.relpath(p, root)} ({n} files)')
    for name in files:
        path = os.path.join(folder, name)
        rel = os.path.relpath(path, root)
        if PRIVATE.match(name):
            private.append(rel)
        if name.lower().endswith(TEXT) and os.path.getsize(path) < 8 << 20 and not rel.lower().startswith('python' + os.sep):
            scanned += 1
            hit = DEV.search(open(path, 'rb').read())
            if hit:
                dev[rel] = hit.group(0)[:90].decode('utf-8', 'replace')
print(f'text files scanned: {scanned}; links: {len(links)} {links[:4]}')
print(f'developer-PC paths in: {len(dev)}')
for k, v in sorted(dev.items())[:25]:
    print(f'   {k} -> {v}')
print(f'private-looking names: {len(private)}')
for p in private[:30]:
    print('   ' + p)
