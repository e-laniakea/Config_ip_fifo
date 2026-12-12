"""Build isolated replay images without modifying archived demo builds."""
import argparse, concurrent.futures, datetime, hashlib, json, os, re, shutil, subprocess, time
from pathlib import Path
import psutil
HERE=Path(__file__).resolve().parent
REV=HERE.parent
DEMO=REV.parent
IP=DEMO.parent
VIVADO=os.getenv('VIVADO_BAT',r'C:\Xilinx\Vivado\2022.2\bin\vivado.bat')
KEYS=['fx1','fx2','ft3','fs3','ft0','ft1','ft2','fs0','fs1','fs2']
def script(key):return HERE/('base.tcl' if key=='fs3' else 'build.tcl')
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def sources(key):
    extra={'fx':[HERE/'fifo_fx.v',DEMO/'campaign_extra/fx_banks.v'],
           'ft':[HERE/'async_strict.v'],'fs':[HERE/'sync_batch.v',HERE/'matrix_core.v']}[key[:2]]
    if key=='fs3':extra=[HERE/'sync_base.v',HERE/'matrix_core.v']
    paths=sorted((IP/'rtl').glob('*.v')) + [DEMO/'common/demo_bridge.v',DEMO/'common/board.xdc',script(key)] + extra
    return {p.relative_to(IP).as_posix():sha(p) for p in paths}
def build(key):
    src=sources(key)
    stamp=datetime.datetime.now().strftime('%Y%m%d_%H%M%S')
    work=IP/'build'/('rev4_'+key+'_'+stamp)
    work.mkdir(parents=True)
    while psutil.virtual_memory().available < 8*2**30:
        print('Low free memory. Waiting before starting',key,flush=True)
        time.sleep(15)
    print('START',key,work,flush=True)
    with (work/'console.txt').open('wb') as f:
        code=subprocess.call([VIVADO,'-mode','batch','-notrace','-nojournal','-log','vivado.log',
            '-source',str(script(key)),'-tclargs',key],cwd=work,stdout=f,stderr=subprocess.STDOUT)
    data=(work/'console.txt').read_text(encoding='utf8',errors='replace')
    timing=re.search(r'RUN_TIMING (\w+) WNS=(\S+) WHS=(\S+)',data)
    if code or not timing or timing[1]!=key or 'RUN_OK '+key not in data or src!=sources(key):
        raise RuntimeError((key,data[-1300:]))
    wns,whs=float(timing[2]),float(timing[3])
    drc=(work/'drc.rpt').read_text(errors='replace')
    if min(wns,whs)<0 or re.search('REQP-18(?:39|40)|Critical Warning',drc,re.I):
        raise RuntimeError(key+' did not meet timing/DRC')
    out=HERE/'out'/key
    out.mkdir(parents=True,exist_ok=True)
    bit=out/(key+'.bit')
    files=[*work.glob('*.rpt'),work/bit.name,work/'console.txt']
    for f in files:shutil.copy2(f,out/f.name)
    bridge={'ft':0x46445430,'fs':0x46445330,'fx':0x46445830}[key[:2]]+int(key[2])
    item={'bit':bit.relative_to(REV).as_posix(),'bit_sha256':sha(bit),'image':key,
          'bridge':f'{bridge:08X}','wns':wns,'whs':whs,'sources':src,
          'reports':{p.name:sha(p) for p in out.glob('*.rpt')}}
    (out/'manifest.json').write_text(json.dumps(item,indent=2),encoding='utf8')
    print('DONE',key,wns,whs,flush=True)
if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('keys',nargs='*')
    ap.add_argument('--jobs',type=int,choices=range(1,5),default=3)
    args=ap.parse_args()
    keys=args.keys or KEYS
    if len(keys)!=len(set(keys)) or not set(keys)<=set(KEYS):raise ValueError(keys)
    failed=False
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as exec_pool:
        tasks=[exec_pool.submit(build,k) for k in keys]
        for f in concurrent.futures.as_completed(tasks):
            try: f.result()
            except Exception as exc:
                print('FAILED',exc,flush=True)
                failed=True
    if failed:raise SystemExit(1)
