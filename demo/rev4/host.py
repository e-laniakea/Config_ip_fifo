"""Replay revision 4 on an already programmed, externally owned Link."""
import csv, hashlib, json
from pathlib import Path
HERE=Path(__file__).resolve().parent
IP=HERE.parents[1]
SIM=IP/'results/rev4'
IDENT=0x46494638
SCENARIOS={'first_pulse','handshake_in_reset','flush_pending','full_retain','m_only','joint','packed_stalls'}

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def require(ok, detail):
    if not ok: raise RuntimeError(detail)

def plan():
    manifest=json.loads((SIM/'uvm.json').read_text(encoding='utf-8'))
    for path,digest in manifest['sources'].items():
        require(sha(IP/path)==digest, f'{path} differs from UVM')
    profiles=manifest['profiles']
    require([r['slot'] for r in profiles]==list(range(8)), 'missing/duplicated UVM profile')
    result=[]
    for profile in profiles:
        f=SIM/profile['file']
        require(sha(f)==profile['sha256'],f'{f} changed since simulation')
        with f.open(newline='',encoding='ascii') as stream: rows=list(csv.DictReader(stream))
        require(len(rows)==profile['steps'] and len(rows)<2048,'invalid length')
        require({r['scenario'] for r in rows}==SCENARIOS,'scenario coverage incomplete')
        require(sum(int(r['push']) for r in rows)==profile['accepted'] and
                sum(int(r['pop']) for r in rows)==profile['delivered'] and rows[-1]['queue']=='0',
                'invalid handshake totals')
        steps=[]
        for step,row in enumerate(rows,1):
            pins,lut,bram=[int(row[k],16) for k in ('pins','lut_post','bram_post')]
            require(int(row['step'])==step and 0<=pins<2**17 and 0<=lut==bram<2**21,
                    f'invalid reference step {step}')
            steps.append(dict(slot=profile['slot'],step=step,scenario=row['scenario'],pins=pins,
                              lut_expected=step<<21|lut,bram_expected=step<<21|bram))
        result.append(steps)
    return result

def verify():
    record=json.loads((HERE/'out/manifest.json').read_text(encoding='utf-8'))
    require(record['bridge']=='46494638' and min(record['wns'],record['whs'])>=0 and
            record['ram_blocks']>=8 and record['gray_buses']==16,'image or timing mismatch')
    require(sha(HERE/record['bit'])==record['bit_sha256'],'image SHA-256 mismatch')
    for path,digest in record['sources'].items():
        require(sha(IP/path)==digest, f'{path} differs from synthesis')
    for path,digest in record['reports'].items():
        require(sha(HERE/'out'/path)==digest, f'{path} differs from route')
    return record

def run(io):
    record=verify()
    jobs=plan()
    rows=[]
    summary=[]
    io.check(IDENT)
    for slot,steps in enumerate(jobs):
        io.w(0,slot)
        require(io.r(0)==slot,f'profile readback failed for {slot}')
        matches=0
        for ref in steps:
            io.w(4,ref['pins'])
            lut=io.r(8)
            bram=io.r(12)
            ok=(lut==ref['lut_expected'] and bram==ref['bram_expected'])
            rows.append({**ref,'lut_read':lut,'bram_read':bram,'pass':ok})
            matches+=int(ok)
        require(io.r(16)==steps[-1]['pins'],'last stimulus mismatch')
        summary.append({'slot':slot,'steps':len(steps),'matched':matches,'pass':matches==len(steps)})
        print(f'FIFO slot {slot}: {matches}/{len(steps)}',flush=True)
    io.check(IDENT)
    require(verify()==record and plan()==jobs,'reference changed during execution')
    return {'pass':all(r['pass'] for r in summary),'profiles':len(summary),'steps':len(rows),
            'matched':sum(r['matched'] for r in summary),'rows':rows,'summary':summary,
            'bit_sha256':record['bit_sha256'],'uvm_sha256':sha(SIM/'uvm.json')}
