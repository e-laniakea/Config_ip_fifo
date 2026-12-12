"""Check all 56 synchronous selector words with a simple clock simulation."""
from pathlib import Path
import subprocess
import tempfile
import host

def main():
    with tempfile.TemporaryDirectory() as tmp:
        t=Path(tmp)
        words=host.load(host.REF/'expected.json')['words']
        for key in ['fs0','fs1','fs2','fs3']:
            ids=[host.pair_id(key,i) for i in range(host.COUNTS[key]//2)]
            (t/(key+'.hex')).write_text(''.join(words[i]+'\n' for i in ids),encoding='ascii')
        files=sorted((host.IP/'rtl').glob('*.v'))+[host.DEMO/'common/demo_bridge.v']+[
            host.HERE/name for name in ['matrix_core.v','sync_batch.v','sync_base.v','sync_tb.sv']]
        subprocess.run(['iverilog','-g2012','-s','sync_tb','-o','check.vvp',*files],cwd=t,check=True)
        text=subprocess.check_output(['vvp','check.vvp'],cwd=t,text=True,timeout=240)
        if text.count('PASS fs')!=4: raise RuntimeError(text)
        (host.REF/'sync_mux.log').write_text(text,encoding='utf-8')
        print(text)
if __name__=='__main__':main()
