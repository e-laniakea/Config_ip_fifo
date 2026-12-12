"""Build independent ModelSim UVM 1.2 sequences and emit auditable vectors."""
import hashlib, json, os, re, shutil, subprocess, sys
from pathlib import Path

IP=Path(__file__).resolve().parents[1]
OUT=IP/'results/rev4'
WORK=IP/'build/rev4_uvm'
SIM=Path(shutil.which('vlog') or 'C:/modeltech64_10.5/win64/vlog.exe').parent
UVM=SIM.parent/'verilog_src/uvm-1.2/src'
GCC=Path(os.environ.get('FIFO_GCC_BIN','C:/Qt/Tools/mingw730_64/bin'))
os.environ['PATH']=str(GCC)+os.pathsep+str(SIM)+os.pathsep+os.environ['PATH']
def sha(path):return hashlib.sha256(path.read_bytes()).hexdigest()
def run(tag, *args):
    p=subprocess.run([str(i) for i in args],cwd=WORK,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=150)
    (WORK/(tag+'.log')).write_bytes(p.stdout)
    s=p.stdout.decode('utf-8','replace')
    if p.returncode or re.search(r'\*\* (Error|Fatal)',s):
        raise RuntimeError(s[-2500:])
    return s

def main():
    WORK.mkdir(exist_ok=True,parents=True)
    OUT.mkdir(exist_ok=True,parents=True)
    files=sorted((IP/'rtl').glob('*.v'))+[IP/'demo/rev4/pair.v',IP/'tb/uvm/rev4_axis.sv']
    if not (WORK/'work').exists():run('lib','vlib','work')
    run('rtl','vlog',*files[:-1])
    run('uvm','vlog','-sv','+define+UVM_NO_DPI','+incdir+'+UVM.as_posix(),UVM/'uvm_pkg.sv',files[-1])
    summary={'sources':{f.relative_to(IP).as_posix():sha(f) for f in files},'profiles':[]}
    for slot in range(8):
        path=OUT/f'axis{slot}.csv'
        log=run('axis'+str(slot),'vsim','-c','rev4_tb',f'-gSLOT={slot}',
            f'+OUT={path.as_posix()}','-do','run -all; quit -f')
        record=re.search(r'\[REV4_PASS\] slot=(\d+) steps=(\d+) accepted=(\d+) delivered=(\d+) flushed=(\d+) held_checks=(\d+)',log)
        if not (record and all(re.search(r'UVM_'+kind+r'\s*:\s*0\s*$',log,re.M) for kind in ['FATAL','ERROR'])):
            raise RuntimeError(log[-2600:])
        row=dict(zip(['slot','steps','accepted','delivered','flushed','held_checks'],map(int,record.groups())))
        if row['slot']!=slot or row['steps']!=len(path.read_text().splitlines())-1:
            raise RuntimeError('wrong profile or incomplete vector file')
        row.update(async_mode=slot>>2,stages=2+((slot>>1)&1),hp=slot&1,file=path.name,sha256=sha(path))
        summary['profiles'].append(row)
        print(record[0],flush=True)
        (OUT/f'axis{slot}.log').write_text(log,encoding='utf-8')
    (OUT/'uvm.json').write_text(json.dumps(summary,indent=2),encoding='utf-8')
if __name__=='__main__':main()
