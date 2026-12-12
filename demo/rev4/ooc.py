"""Independent two-clock OOC sanity check on both 32-bit lane directions."""
import datetime, hashlib, json, os, subprocess
from pathlib import Path

HERE=Path(__file__).resolve().parent
IP=HERE.parents[1]
OUT=IP/'results/rev4/ooc'
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    inputs=sorted((IP/'rtl').glob('*.v'))+[HERE/'ooc.v',HERE/'ooc.tcl',IP/'constraints/config_fifo_cdc.tcl']
    src={p.relative_to(IP).as_posix():digest(p) for p in inputs}
    work=IP/'build'/('rev4_ooc_'+datetime.datetime.now().strftime('%Y%m%d_%H%M%S'))
    work.mkdir(parents=True)
    print(work,flush=True)
    vivado=os.getenv('VIVADO_BAT',r'C:\Xilinx\Vivado\2022.2\bin\vivado.bat')
    with (work/'console.txt').open('wb') as f:
        code=subprocess.call([vivado,'-mode','batch','-nojournal','-notrace','-log','vivado.log',
            '-source',str(HERE/'ooc.tcl')],cwd=work,stdout=f,stderr=subprocess.STDOUT)
    data=(work/'console.txt').read_text(encoding='utf-8',errors='replace')
    print(data[-1000:])
    if code or 'OOC_PASS ' not in data or any(digest(IP/n)!=h for n,h in src.items()):
        raise RuntimeError('OOC build or source identity check failed')
    if 'VIOLATED' in (OUT/'skew.rpt').read_text() or 'REQP-18' in (OUT/'drc.rpt').read_text():
        raise RuntimeError('OOC skew or block RAM DRC failed')
    results={p.name:digest(p) for p in [*OUT.glob('*.rpt'),OUT/'summary.txt']}
    (OUT/'manifest.json').write_text(json.dumps({'sources':src,'reports':results},indent=2),encoding='utf-8')
if __name__=='__main__':main()
