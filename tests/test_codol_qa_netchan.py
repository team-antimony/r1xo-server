"""Compile/run isolated native regression; no server build or runtime changes.

The C harness links the real codol_netchan.c and codol_wire.c using engine
headers. Extract the actual SV_PacketEvent qport-read seam so its QA and legacy
branches can also run without linking the complete server. Temporary build
artifacts live only in scratch, not bin/ or obj/.
"""
from pathlib import Path
import os
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
GCC = Path('C:/msys64/mingw32/bin/gcc.exe')
source = (ROOT / 'src/sv_main.c').read_text()
start = source.index('void SV_PacketEvent(')
end = source.index('// find which client', start)
seam = source[start:end]
# The final preprocessor block before client lookup owns the qport decision.
block_start = seam.rfind('#ifdef CODOL_SERVER')
block = seam[block_start:] if block_start >= 0 else ''
if 'qport =' in block and block.rstrip().endswith('#endif'):
    fragment = block
else:
    match = re.search(r'(?m)^    qport = MSG_ReadShort\( msg \);[^\n]*', seam)
    if not match:
        raise RuntimeError('Cannot locate SV_PacketEvent qport-read seam')
    fragment = match.group(0)
os.environ['PATH'] = str(GCC.parent) + os.pathsep + os.environ['PATH']
SCRATCH = Path.home() / 'AppData/Local/hermes/cache/scratch'
SCRATCH.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(prefix='qa-netchan-', dir=SCRATCH) as tmp:
    build = Path(tmp)
    os.environ['TMP'] = os.environ['TEMP'] = os.environ['TMPDIR'] = str(build)
    (build / 'test_codol_qa_netchan_event.inc').write_text(
        'static unsigned event_qport(msg_t *msg) { unsigned short qport;\n'
        + fragment + '\nreturn qport; }\n')
    exe = build / 'test_codol_qa_netchan.exe'
    cmd = [str(GCC), '-std=gnu99', '-Wall', '-Wextra', '-Werror', '-DCODOL_SERVER', '-ffunction-sections',
           '-fdata-sections', '-Wl,--gc-sections', '-I'+str(ROOT/'src'),
           '-I'+str(ROOT/'src/codol/net'), '-I'+str(build),
           str(ROOT/'tests/test_codol_qa_netchan.c'),
           str(ROOT/'src/codol/net/codol_netchan.c'),
           str(ROOT/'src/codol/net/codol_wire.c'), '-o', str(exe)]
    print('COMPILE:', subprocess.list2cmdline(cmd), flush=True)
    subprocess.run(cmd, check=True)
    result = subprocess.run([str(exe)])
    raise SystemExit(result.returncode)
