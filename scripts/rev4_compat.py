"""Compatibility and equivalence checks. Legacy output files remain untouched."""
import argparse, hashlib, json, shutil, subprocess, sys, tempfile
from pathlib import Path
IP=Path(__file__).resolve().parents[1]
OUT=IP/'results/rev4'
def run(cwd,*args):
    data=subprocess.run(list(map(str,args)),cwd=cwd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=800)
    result=data.stdout.decode('utf-8',errors='replace').replace('\r\r\n','\n').replace('\r\n','\n')
    if data.returncode or 'FATAL:' in result: raise RuntimeError(result[-2300:])
    return result

def equivalent():
    with tempfile.TemporaryDirectory() as temp:
        run(temp,'iverilog','-g2012','-s','rev4_equiv','-o','pairs.vvp',
            IP/'tb/sweep/rev4_equiv.sv',*sorted((IP/'rtl').glob('*.v')))
        log=run(temp,'vvp','pairs.vvp')
    if 'PASS 112 BRAM/LUTRAM pairs' not in log: raise RuntimeError(log)
    (OUT/'equiv.txt').write_text(log,encoding='utf-8')
    print(log,flush=True)

def fixtures():
    demo=IP/'demo'
    fx=demo/'campaign_extra'
    text=[]
    for image in (1,2):
        data=run(IP,sys.executable,'-B',fx/'check_replay.py',IP,image)
        text.append(data)
        print(data[-380:],flush=True)
    with tempfile.TemporaryDirectory() as temp:
        clone=Path(temp)/'demo'
        shutil.copytree(demo/'campaign',clone/'campaign')
        shutil.copytree(demo/'common',clone/'common')
        shutil.copy2(demo/'matrix_core.v',clone/'matrix_core.v')
        for name,key in [('', 'words'),('_strict','pairs')]:
            v=clone/'campaign/sim'
            data=run(v,sys.executable,'-B',v/f'verify{name}.py',IP)
            fname=f'expected{name}.json'
            old=json.loads((demo/'campaign/sim'/fname).read_text())
            new=json.loads((v/fname).read_text())
            if old[key]!=new[key]:raise RuntimeError(fname+' prediction changed')
            text.append(data+'Legacy '+key+' unchanged. Prior source hash '+old['sha256']+'\n')
            print(text[-1],flush=True)
    (OUT/'legacy_replay.txt').write_text(''.join(text),encoding='utf-8')

def original():
    with tempfile.TemporaryDirectory() as temp:
        w=Path(temp)
        for folder in ['rtl','scripts','tb']:
            shutil.copytree(IP/folder,w/folder)
        for script in ['run_matrix','run_axis_reset','run_formal','run_mutation']:
            print(run(w,sys.executable,'-B',w/'scripts'/(script+'.py')),flush=True)
        shell=shutil.which('powershell.exe') or 'pwsh'
        opts=[shell,'-NoProfile','-File']
        sweep=run(w,*opts,'scripts/run_sweep.ps1')
        if 'ALL 27 SWEEP' not in sweep:raise RuntimeError(sweep[-1200:])
        print(sweep[-150:],flush=True)
        text=[]
        for hp in [0,1]:
            data=run(w,*opts,'scripts/run_uvm.ps1','-HighPerformance',hp,'-MetricsFile',f'build/depth_hp{hp}.csv')
            if 'ALL 17 UVM' not in data or data.count('PASS [fifo_')!=17:raise RuntimeError(data[-2000:])
            print(data[-140:],flush=True)
            text.append(data)
            shutil.copy2(w/f'build/depth_hp{hp}.csv',OUT)
        for f in (w/'results').glob('*summary.txt'):shutil.copy2(f,OUT)
        (OUT/'legacy.log').write_text(''.join(text),encoding='utf-8')
if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--fixtures',action='store_true',help='also check historical FPGA references')
    parser.add_argument('--original',action='store_true',help='also rerun the legacy FIFO regression')
    args=parser.parse_args()
    OUT.mkdir(parents=True,exist_ok=True)
    equivalent()
    if args.fixtures:fixtures()
    if args.original:original()
