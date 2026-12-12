"""Cycle-accurate check from the register bus through both BUFGCE models."""
import subprocess, tempfile
from pathlib import Path
from host import HERE,IP,SIM,plan

def main():
    steps=[r for profile in plan() for r in profile]
    with tempfile.TemporaryDirectory() as td:
        t=Path(td)
        (t/'vectors.txt').write_text(''.join('{slot} {step} {pins:x} {lut_expected:x} {bram_expected:x}\n'.format(**r)
                                            for r in steps),encoding='ascii')
        subprocess.run(['iverilog','-g2012','-s','replay_tb','-o','replay.vvp',HERE/'replay_tb.sv',
                       HERE/'fifo_rev4.v',HERE/'pair.v',*sorted((IP/'rtl').glob('*.v'))],check=True,cwd=t)
        data=subprocess.check_output(['vvp','replay.vvp'],cwd=t,text=True)
        if f'PASS UART backend: {len(steps)} events' not in data:raise RuntimeError(data)
        (SIM/'replay.txt').write_text(data,encoding='utf-8')
        print(data)
if __name__=='__main__':main()
