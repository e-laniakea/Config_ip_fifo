"""Generate the isolated 35T image. Fail closed on source or report mismatch."""
import datetime, hashlib, json, os, re, shutil, subprocess
from pathlib import Path

HERE=Path(__file__).resolve().parent
IP=HERE.parents[1]
OUT=HERE/'out'
VIVADO=os.getenv('VIVADO_BAT',r'C:\Xilinx\Vivado\2022.2\bin\vivado.bat')

def sha(path):return hashlib.sha256(path.read_bytes()).hexdigest()
def sources():
    files=sorted((IP/'rtl').glob('*.v'))+[IP/'demo/common/board.xdc',IP/'demo/common/demo_bridge.v',
        HERE/'fifo_rev4.v',HERE/'pair.v',HERE/'build.tcl']
    return {p.relative_to(IP).as_posix():sha(p) for p in files}
def main():
    src=sources()
    work=IP/'build'/('fifo_rev4_'+datetime.datetime.now().strftime('%Y%m%d_%H%M%S'))
    work.mkdir(parents=True)
    print(work,flush=True)
    with (work/'console.txt').open('wb') as f:
        code=subprocess.call([VIVADO,'-mode','batch','-nojournal','-notrace','-log','vivado.log',
            '-source',str(HERE/'build.tcl')],cwd=work,stdout=f,stderr=subprocess.STDOUT)
    data=(work/'console.txt').read_text(encoding='utf-8',errors='replace')
    print(data[-1500:],flush=True)
    timing=re.search(r'FIFO_TIMING WNS=(\S+) WHS=(\S+) BRAM=(\d+) BUSES=(\d+)',data)
    if code or not timing or 'FIFO_BUILT 46494638' not in data or src!=sources():
        raise RuntimeError('build failed or inputs changed')
    wns,whs=map(float,timing.groups()[:2])
    brams,buses=map(int,timing.groups()[2:])
    drc=(work/'drc.rpt').read_text(errors='replace')
    skew=(work/'skew.rpt').read_text(errors='replace')
    if (min(wns,whs)<0 or brams<8 or buses!=16 or 'VIOLATED' in skew or
        re.search('REQP-18(?:39|40)|Critical Warning',drc,re.I)):
        raise RuntimeError('post-route checks failed')
    OUT.mkdir(exist_ok=True)
    for p in [*work.glob('*.rpt'),work/'fifo_rev4.bit',work/'console.txt']:
        shutil.copy2(p,OUT/p.name)
    record={'bit':'out/fifo_rev4.bit','bit_sha256':sha(OUT/'fifo_rev4.bit'),
        'bridge':'46494638','wns':wns,'whs':whs,'sources':src,'ram_blocks':brams,'gray_buses':buses,
        'reports':{p.name:sha(p) for p in OUT.glob('*.rpt')}}
    (OUT/'manifest.json').write_text(json.dumps(record,indent=2),encoding='utf-8')
    print(json.dumps(record),flush=True)
if __name__=='__main__':main()
