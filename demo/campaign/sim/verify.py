"""Recreate the expected words directly from all original fifo_case instances."""
import hashlib,json,subprocess,sys,tempfile
from pathlib import Path
here=Path(__file__).resolve().parent
ip=Path(sys.argv[1]) if len(sys.argv)>1 else here.parents[2]
src=[here/'compare.sv',here.parent/'async_batch.v',here.parents[1]/'matrix_core.v',
     ip/'tb/sweep/fifo_matrix_tb.sv',*sorted((ip/'rtl').glob('*.v'))]
h=hashlib.sha256()
for p in src:
    h.update(p.name.encode()+b'\0'+p.read_bytes().replace(b'\r\n',b'\n'))
with tempfile.TemporaryDirectory() as d:
    binary=Path(d)/'sim'
    subprocess.run(['iverilog','-g2012','-s','compare','-o',binary,*src],check=True)
    run=subprocess.run(['vvp',binary],stdout=subprocess.PIPE,text=True,timeout=400)
    if run.returncode or 'PASS 112 pairs' not in run.stdout: raise ValueError(run.stdout[-1000:])
words={int(idx):word for tag,idx,word in (s.split() for s in run.stdout.splitlines() if s.startswith('MATCH '))}
assert sorted(words)==list(range(112))
path=here/'expected.json'
path.write_text(json.dumps(dict(sha256=h.hexdigest(),words=[words[j] for j in range(112)]),indent=2)+'\n')
print('PASS 112 pairs',h.hexdigest())
