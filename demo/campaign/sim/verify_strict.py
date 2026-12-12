"""Compare all four top-level schedulers and HP signatures with the original async cases."""
from pathlib import Path
import hashlib
import json
import subprocess
import sys
import tempfile

here=Path(__file__).resolve().parent
ip=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else here.parents[2]
bridge=here.parents[1]/'common/demo_bridge.v'
if not bridge.is_file():
    bridge=here.parents[2]/'common/demo_bridge.v'
src=[here/'compare_strict.sv',here.parent/'async_strict.v',bridge,
     ip/'tb/sweep/fifo_matrix_tb.sv',*sorted((ip/'rtl').glob('*.v'))]
h=hashlib.sha256()
for path in src:
    h.update(path.name.encode()+b'\0'+path.read_bytes().replace(b'\r\n',b'\n'))
with tempfile.TemporaryDirectory() as tmp:
    sim=Path(tmp)/'strict.vvp'
    subprocess.run(['iverilog','-g2012','-s','compare_strict','-o',sim,*src],check=True)
    result=subprocess.run(['vvp',sim],capture_output=True,text=True,timeout=450)
    if result.returncode or 'PASS 56 strict pairs' not in result.stdout:
        raise ValueError(result.stdout[-2000:]+result.stderr[-1000:])
pairs={}
legacy=json.loads((here/'expected.json').read_text())['words']
for line in result.stdout.splitlines():
    if not line.startswith('MATCH '):
        continue
    _,idx,status,h0,h1=line.split()
    if idx in pairs or legacy[int(idx)]!=status or int(h0,16)==int(h1,16):
        raise ValueError(line)
    pairs[idx]=[status,h0,h1]
if sorted(map(int,pairs))!=[k for k in range(112) if k&8]:
    raise ValueError('Missing asynchronous DUT pair')
if len({sig for row in pairs.values() for sig in row[1:]})!=112:
    raise ValueError('Signature alias among 112 HP results')
body=dict(sha256=h.hexdigest(),pairs={str(i):pairs[str(i)] for i in sorted(map(int,pairs))})
(here/'expected_strict.json').write_text(json.dumps(body,indent=2)+'\n',encoding='ascii')
print('PASS 56 strict pairs, 112 different HP signatures',h.hexdigest())
