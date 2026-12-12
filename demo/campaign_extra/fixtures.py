"""Convert passing ModelSim transcripts into replayable, deterministic vector files."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
from itertools import groupby
import re
from configurations import configurations
from capture import validate


def read_events(path):
    """Respect reset assertions between edges. Merge only truly simultaneous W and R."""
    lines = [line.split() for line in path.read_text().splitlines()]
    for ts, records in groupby(lines,lambda line:int(line[0])):
        records=list(records)
        edges = [line for line in records if line[1]!='E']
        seen = False
        for row in records:
            if row[1]=='E':
                if 'x' not in row[2] and 'z' not in row[2]:
                    yield ts,int(row[2],2),None,None
            elif not seen:
                seen=True
                if len(edges)>1 and (len(edges)!=2 or set(x[1] for x in edges)!={'W','R'}):
                    raise ValueError(f"{path.name} unexpected edge at {ts} ps")
                if any(x[2:]!=row[2:] for x in edges):
                    raise ValueError(f"{path.name} simulator race at {ts} ps")
                _,_,pins,din,status,payload = row
                mask = sum(16 if r[1]=='W' else 32 for r in edges)
                controls = int(re.sub('[xz]','0',pins),2)
                if re.search('[xz]',pins+din) and controls&4 and mask&16 and controls&3==3:
                    raise ValueError(f"{path.name} unknown data at {ts} ps")
                din = int(re.sub('[xz]','0',din),16)
                result = None
                if re.search('[xzXZ]',status+payload):
                    if controls&3==3 or ts>20000:
                        raise ValueError(f"{path.name} unknown output at {ts} ps")
                else:
                    result = int(status+payload,16)
                    mask |= 64
                yield ts,mask|controls,din,result


def encode(events):
    """Compress repeated DIN into at most four control bitslices per write."""
    commands=[]
    last=0
    packed=[]
    def flush():
        if packed:
            commands.append([0x2000+4*(len(packed)-1),int.from_bytes(packed,'little')])
            packed.clear()
    for ts,control,din,_ in events:
        if din is None or din==last:
            packed.append(control)
            if len(packed)==4:
                flush()
        else:
            flush()
            for i in range(1,8):
                if ((din ^ last) >> (32*i)) & 0xffffffff:
                    commands.append([0x40+i*4,(din>>(32*i)) & 0xffffffff])
            commands.append([0x1000+4*control,din&0xffffffff])
            last=din
    flush()
    return commands


def sign(events, axis, sync):
    # Matches the nine lane accumulators in fx_controller. Every known
    # pre-edge stimulus samples all flags, counts and valid data.
    state=[0]*9
    w=r=checked=0
    for _,control,_,result in events:
        if result is None:
            continue
        checked+=1
        status=result>>256
        write_ok = bool(status&8) if axis else not (status & 0x840)
        read_ok = bool(status&1) if axis else not (status & 0x021)
        if control&16 and control&4 and write_ok:
            w+=1
        if control&(16 if sync else 32) and control&8 and read_ok:
            r+=1
        for i,h in enumerate(state):
            word=(result>>(32*i))&0xffffffff
            state[i]=(((h<<7)|(h>>25))+(word^(0x9e3779b9+i)))&0xffffffff
    return dict(steps=len(events),checked=checked,writes=w,reads=r,hashes=state)


def build(ip,out,image,limit=None):
    if limit is None:
        validate(ip,out,image)
    runs=[]
    keys={}
    vectors=[]
    transcript=(out/'command.log').read_text(errors='replace')
    for i,t in enumerate(configurations(ip,image)):
        if limit is not None and i>=limit:
            break
        idx=keys.setdefault((t['top'],t['args']),i)
        path=out/f"trace_{idx}_{t['top']}.{t['instance']}.txt"
        events=list(read_events(path))
        if not events:
            raise ValueError(f"no reference captured for {path}")
        axis=t['config'].startswith('fx_axis')
        sync='#(0,' in t['config']
        counts=sign(events,axis,sync)
        if not counts['checked']:
            raise ValueError(f"no samples in {path}")
        body=transcript.partition(f'FXBEGIN_{idx}\n')[2].partition(f'FXEND_{idx}\n')[0]
        if image==2:
            check=re.search(r'accepted_wr=(\d+) accepted_rd=(\d+)',body)
            expected=f"FIFO_CFG MEM_TYPE={'BRAM' if 'USE_BRAM=1' in t['args'] else 'AUTO'} "
            if not check or expected not in body or 'HIGH_PERFORMANCE='+t['id'][-1] not in body:
                raise ValueError(f"missing UVM configuration or metrics in {path}")
            handshakes=tuple(map(int,check.groups()))
        elif t['top']=='sweep_tb':
            check=re.search(r'words=(\d+)->(\d+)',body)
            if not check:
                raise ValueError(f"missing sweep word counts in {path}")
            handshakes=tuple(map(int,check.groups()))
        elif t['top']=='axis_reset_tb':
            handshakes=(46,18)
        else:
            handshakes={'dut':(200,200),'dut_sync':(12,8),'dut_nosync':(0,0)}[t['instance']]
        if (counts['writes'],counts['reads'])!=handshakes:
            raise ValueError(f"{path.name} accepted counts {counts} differ from {handshakes}")
        commands=encode(events)
        data=dict(t,**counts,commands=commands,
                  trace_sha256=hashlib.sha256(path.read_bytes()).hexdigest())
        runs.append(data)
        print(i,t['id'],t['instance'],counts['writes'],counts['reads'],len(events),len(commands))
        vectors.append(events)
    if limit is None and len({t['id'] for t in runs}) != (35 if image==1 else 34):
        raise ValueError('unexpected case count')
    body=dict(image=f'fifo_fx{image}',cases=runs)
    return body,vectors


def save(body,dest):
    raw=json.dumps(body,ensure_ascii=False,separators=(',',':')).encode('utf-8')
    dest.write_bytes(gzip.compress(raw,mtime=0))


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('ip',type=Path)
    p.add_argument('out',type=Path)
    p.add_argument('image',type=int,choices=(1,2))
    opt=p.parse_args()
    body,_=build(opt.ip,opt.out,opt.image)
    save(body,Path(__file__).with_name(body['image']+'.json.gz'))
