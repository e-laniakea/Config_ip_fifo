"""Compare hardware readback for the ten revision-4 FIFO replay images."""
import gzip
from hashlib import sha256
import json
from pathlib import Path

HERE=Path(__file__).resolve().parent
REV=HERE.parent
DEMO=REV.parent
IP=DEMO.parent
REF=IP/'results/rev4/legacy'
COUNTS={'fs0':16,'fs1':16,'fs2':16,'fs3':64,'ft0':20,'ft1':18,'ft2':18,'ft3':56,'fx1':35,'fx2':34}

def sha(path):return sha256(path.read_bytes()).hexdigest()
def load(path):return json.loads(path.read_text(encoding='utf-8'))
def require(cond,reason):
    if not cond:raise RuntimeError(reason)

def verified(key):
    require(key in COUNTS,key)
    folder=HERE/'out'/key
    meta=load(folder/'manifest.json')
    ident={'ft':0x46445430,'fs':0x46445330,'fx':0x46445830}[key[:2]]+int(key[2])
    require(meta['image']==key and int(meta['bridge'],16)==ident,'wrong image')
    require(min(meta['wns'],meta['whs'])>=0 and sha(REV/meta['bit'])==meta['bit_sha256'],'bit or timing')
    index=load(REF/'reference.json')
    for base,files in [(IP,meta['sources']),(folder,meta['reports']),(IP,index['sources']),(REF,index['outputs'])]:
        for path,digest in files.items():require(sha(base/path)==digest,'stale dependency '+path)
    return ident,meta['bit_sha256'],sha(REF/'reference.json')

def vectors(key):
    file=DEMO/'campaign_extra'/('fifo_'+key+'.json.gz')
    data=json.loads(gzip.decompress(file.read_bytes()))
    cases=data['cases']
    require(data['image']=='fifo_'+key and len(cases)==(37 if key=='fx1' else 34),'wrong vectors')
    return cases

def replay(io,key):
    indexed={}
    for test in vectors(key):
        io.w(0,test['slot'])
        for addr,value in test['commands']:io.w(addr,value)
        actual=[io.r(a) for a in (0,4,8,*range(0x80,0xa4,4))]
        expected=[test['slot'],test['steps'],test['checked'],*test['hashes']]
        name=(test['group'],test['id'])
        row=indexed.setdefault(name,{'group':name[0],'id':name[1],'pass':True,
                              'actual':[],'expected':[],'instances':[]})
        row['actual'].extend(actual)
        row['expected'].extend(expected)
        row['pass'] &= actual==expected
        row['instances'].append({'slot':test['slot'],'name':test['instance'],'config':test['config'],
                                 'source':test['top'],'trace_sha256':test['trace_sha256'],
                                 'commands':len(test['commands']),'reference_writes':test['writes'],
                                 'reference_reads':test['reads']})
        print(key,'slot',test['slot'],test['id'],actual==expected,flush=True)
    return list(indexed.values())

def pair_id(key,slot):
    bank=int(key[2])
    if key=='fs3':return slot if slot<8 else ((slot-8)//4+1)*16+2*(slot%4)
    k=slot if bank==3 else slot*3+bank
    return k//4*16+2*(k%4)+(17 if key.startswith('fs') else 8 if bank==3 else 9)

def matrix(io,key):
    words=load(REF/'expected.json')['words']
    strict=load(REF/'expected_strict.json')['pairs']
    is_async=key.startswith('ft')
    if is_async:require(io.r(0x180)==0x53545231,'wrong strict signature marker')
    rows=[]
    for slot in range(COUNTS[key]//2):
        idx=pair_id(key,slot)
        expected=[int(words[idx],16)]
        actual=[io.r(slot*4)]
        if is_async:
            reference=[int(v,16) for v in strict[str(idx)]]
            require(expected[0]==reference[0],'incompatible reference status')
            expected=reference
            actual.extend([io.r(0x80+slot*4),io.r(0x100+slot*4)])
        status=actual[0]
        group=idx//16
        nw=(status>>9)&511
        nr=status&511
        good=(status>>28==11 and nw==32*(1<<group if group<4 else 1)
              and nr==32*(1<<max(group-3,0)) and actual==expected)
        for hp in [0,1]:
            rows.append({'group':'FIFO_MIN','id':f'ID{idx:03d}-H{hp}','slot':slot,'hp':hp,
                         'pair_id':idx,'actual':actual,'expected':expected,'pass':good,
                         'ticks':(status>>18)&1023,'writes':nw,'reads':nr})
    return rows

def run(io,key):
    ident,bit,reference=verified(key)
    io.check(ident)
    rows=replay(io,key) if key.startswith('fx') else matrix(io,key)
    require(len(rows)==len({(r['group'],r['id']) for r in rows})==COUNTS[key],'case coverage')
    io.check(ident)
    require(verified(key)==(ident,bit,reference),'changed inputs')
    return {'pass':all(r['pass'] for r in rows),'rows':rows,'cases':len(rows),
            'matched':sum(r['pass'] for r in rows),'image':key,'reference_sha256':reference,
            'bit_sha256':bit}
