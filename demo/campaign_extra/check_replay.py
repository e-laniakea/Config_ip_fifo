"""Icarus replay of every host write/read. With --traces, compare every sampled edge too."""
import argparse
import gzip
import json
from pathlib import Path
import subprocess
import tempfile

HERE=Path(__file__).resolve().parent


def check(ip,image,body,vectors=None,start=0):
    with tempfile.TemporaryDirectory(prefix='fifo_fx_check_') as tmp:
        tmp=Path(tmp)
        with (tmp/'commands.txt').open('w') as f:
            cases=body['cases'][start:]
            print(len(cases),file=f)
            for t in cases:
                print(t['slot'],len(t['commands']),t['steps'],t['checked'],file=f)
                for addr,data in t['commands']:
                    print(f'{addr:04x}{data:08x}',file=f)
                for h in t['hashes']:
                    print(f'{h:08x}',file=f)
        if vectors is not None:
            with (tmp/'golden.txt').open('w') as g:
                for events in vectors[start:]:
                    held=0
                    for ts,ev,din,result in events:
                        if din is not None:
                            held=din
                        print(f'{ts} {ev:x} {held:x} {result or 0:x}',file=g)
        subprocess.run(['iverilog','-g2012','-s','replay_tb',f'-Preplay_tb.IMAGE={image}',
                        '-o','replay.vvp', HERE/'replay_tb.sv.in',HERE/'fifo_fx.v',HERE/'fx_banks.v',
                        *sorted((ip/'rtl').glob('*.v'))],check=True,cwd=tmp)
        subprocess.run(['vvp','replay.vvp'],check=True,cwd=tmp)


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('ip',type=Path)
    p.add_argument('image',type=int,choices=(1,2))
    p.add_argument('--traces',type=Path)
    p.add_argument('--start',type=int,default=0)
    p.add_argument('--limit',type=int)
    opt=p.parse_args()
    if opt.traces:
        from fixtures import build
        body,vectors=build(opt.ip,opt.traces,opt.image,opt.limit)
        if opt.limit is None and (HERE/f'fifo_fx{opt.image}.json.gz').exists():
            old=json.loads(gzip.decompress((HERE/f'fifo_fx{opt.image}.json.gz').read_bytes()))
            if body!=old:
                raise ValueError('archived vectors differ, check simulation seed or regenerate')
    else:
        vectors=None
        body=json.loads(gzip.decompress((HERE/f'fifo_fx{opt.image}.json.gz').read_bytes()))
    check(opt.ip.resolve(),opt.image,body,vectors,opt.start)
