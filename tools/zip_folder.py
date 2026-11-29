"""zip_folder.py <folder> <zip>: zip a folder (its own name as the top level), names stored as UTF-8, ZIP64.
Windows' tar.exe crashes on the game's non-English file names. The game's packs are already compressed, so they are
stored as they are; everything else is deflated."""
import os
import sys
import zipfile

folder, target = os.path.abspath(sys.argv[1]), sys.argv[2]
STORED = ('.ifs', '.ff', '.iwd', '.bk2', '.mp3', '.png', '.jpg', '.zip', '.pak')
top = os.path.basename(folder)
count = 0
with zipfile.ZipFile(target, 'x', allowZip64=True) as z:
    for root, dirs, files in os.walk(folder):
        dirs.sort()
        relative = os.path.relpath(root, folder).replace(os.sep, '/')
        prefix = top if relative == '.' else f'{top}/{relative}'
        if not files and not dirs:
            z.writestr(prefix + '/', b'')  # keep empty folders (state\profiles)
        for name in sorted(files):
            method = zipfile.ZIP_STORED if name.lower().endswith(STORED) else zipfile.ZIP_DEFLATED
            z.write(os.path.join(root, name), f'{prefix}/{name}', compress_type=method, compresslevel=5)
            count += 1
print(f'  {count} files zipped')
