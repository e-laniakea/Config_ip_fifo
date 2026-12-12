"""Rerun the original FIFO boards' predictions with the revision 4 wrappers."""
import hashlib, json, shutil, subprocess, sys, tempfile
from pathlib import Path

HERE=Path(__file__).resolve().parent
DEMO=HERE.parents[1]
IP=DEMO.parent
OUT=IP/'results/rev4/legacy'
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
def run(work,*args):
    proc=subprocess.run([sys.executable,'-B',*map(str,args)],cwd=work,stdout=subprocess.PIPE,
                        stderr=subprocess.STDOUT,timeout=800)
    data=proc.stdout.decode('utf-8','replace').replace('\r\n','\n')
    if proc.returncode or 'FATAL:' in data:raise RuntimeError(data[-1500:])
    print(data[-210:],flush=True)
    return data
def main():
    OUT.mkdir(parents=True,exist_ok=True)
    files=[*sorted((IP/'rtl').glob('*.v')),HERE/'fifo_fx.v',HERE/'async_strict.v',HERE/'matrix_core.v',
        DEMO/'campaign_extra/fx_banks.v',DEMO/'campaign_extra/replay_tb.sv.in',
        DEMO/'campaign_extra/check_replay.py',DEMO/'common/demo_bridge.v',
        DEMO/'campaign/async_batch.v',IP/'tb/sweep/fifo_matrix_tb.sv']
    logs=[]
    with tempfile.TemporaryDirectory() as tmp:
        demo=Path(tmp)/'demo'
        sim=demo/'campaign/sim'
        fx=demo/'campaign_extra'
        for directory in ('campaign','campaign_extra','common'):shutil.copytree(DEMO/directory,demo/directory)
        shutil.copy2(HERE/'matrix_core.v',demo)
        shutil.copy2(HERE/'async_strict.v',demo/'campaign')
        shutil.copy2(HERE/'fifo_fx.v',fx)
        for i,count in [(1,37),(2,34)]:
            data=run(fx,fx/'check_replay.py',IP,i)
            if data.count('PASS image=')!=count:raise RuntimeError('incomplete trace replay')
            logs.append(data)
            files.append(DEMO/f'campaign_extra/fifo_fx{i}.json.gz')
        for ending,key in [('', 'words'),('_strict','pairs')]:
            fname='expected'+ending+'.json'
            files.extend(DEMO/'campaign/sim'/n for n in ['verify'+ending+'.py','compare'+ending+'.sv',fname])
            logs.append(run(sim,sim/('verify'+ending+'.py'),IP))
            old=json.loads((DEMO/'campaign/sim'/fname).read_text())
            new=json.loads((sim/fname).read_text())
            if old[key]!=new[key]:raise RuntimeError('original expected values changed')
            shutil.copy2(sim/fname,OUT/fname)
    (OUT/'verification.log').write_text(''.join(logs),encoding='utf8')
    rec={'sources':{f.relative_to(IP).as_posix():sha(f) for f in files},
         'outputs':{name:sha(OUT/name) for name in ['verification.log','expected.json','expected_strict.json']}}
    (OUT/'reference.json').write_text(json.dumps(rec,indent=2),encoding='utf8')
if __name__=='__main__':main()
