"""Offline packet replay and JTAG evidence checks. No COM or device access."""
import argparse, contextlib, csv, hashlib, importlib.util, io, json, struct
from pathlib import Path
HERE=Path(__file__).resolve().parent
OUT=HERE.parents[1]/'results/rev4'

def module(path):
    spec=importlib.util.spec_from_file_location('readback_'+path.parent.name,path)
    mod=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod
PRIMARY=module(HERE/'host.py')
LEGACY=module(HERE/'legacy/host.py')

def check(ok,reason):
    if not ok:raise ValueError(reason)
def sha(path):return hashlib.sha256(path.read_bytes()).hexdigest()
def load(path):return json.loads(path.read_text(encoding='utf-8'))

# Table implementation independent of the live bridge driver.
def polynomial(value):
    for _ in range(8):
        value=(value<<1)^(0x107 if value&0x80 else 0)
    return value
LUT=tuple(polynomial(i) for i in range(256))
def crc(raw):
    state=0
    for b in raw:state=LUT[state^b]
    return state

class Readback:
    def __init__(self,file):
        with file.open(newline='',encoding='ascii') as f:self.trace=list(csv.DictReader(f))
        self.n=self.bad=0
    def packet(self,command,addr,value=0,negative=False):
        row=self.trace[self.n]
        self.n+=1
        request=bytes.fromhex(row['request'])
        response=bytes.fromhex(row['reply'])
        check(int(row['no'])==self.n and len(request)==9 and len(response)==7,('shape',self.n))
        check(request[:8]==struct.pack('<BBHI',165,command,addr,value),('request',self.n))
        check((crc(request[:8])^int(negative))==request[8],('request CRC',self.n))
        check(response[:2]==bytes([90,int(negative)]) and crc(response[:6])==response[6],('reply',self.n))
        self.bad+=int(negative)
        return int.from_bytes(response[2:6],'little')
    def r(self,a):return self.packet(82,a)
    def w(self,a,v):self.packet(87,a,v)
    def check(self,ident):
        check(self.r(0xff00)==ident,'wrong bridge')
        self.w(0xff04,0xa55a0099)
        self.packet(87,0xff04,0x1234,True)
        check(self.r(0xff04)==0xa55a0099,'bad CRC write accepted')

def audit(folder,key):
    summary=load(folder/'summary.json')
    check(summary['complete'] and summary['key']==key and summary['data']['pass'],'incomplete run')
    meta=load((HERE if key=='fifo' else HERE/'legacy')/'out'/('' if key=='fifo' else key)/'manifest.json')
    check(summary['build']==meta,'manifest differs from run')
    jtag=(folder/'jtag.txt').read_text(errors='replace')
    for mark in ['BOARD_PROBE_OK xc7a35t','BOARD_PROGRAM_OK ','BIT04_END_OF_STARTUP_(EOS)_STATUS=1',
                 'BIT13_DONE_INTERNAL_SIGNAL_STATUS=1','BIT14_DONE_PIN=1']:
        check(mark in jtag,'missing '+mark)
    lines=[s for s in jtag.splitlines() if s.startswith('BOARD_PROGRAM_OK ')]
    check(len(lines)==1 and lines[0].replace(chr(92),'/').endswith('/'+meta['bit']),'unexpected programmed file')
    link=Readback(folder/'packets.csv')
    ident=int(meta['bridge'],16)
    link.check(ident)
    with contextlib.redirect_stdout(io.StringIO()):
        result=PRIMARY.run(link) if key=='fifo' else LEGACY.run(link,key)
    link.check(ident)
    check(link.n==len(link.trace)==summary['packets'] and result==summary['data'] and result['pass'],'replay mismatch')
    total=result.get('cases',result.get('steps'))
    check(total==len(result['rows'])==result['matched'],'missing samples')
    row=dict(key=key,run=folder.name,port=summary['port'],finish=summary['finish'],
             unit='step' if key=='fifo' else 'case',total=total,matched=result['matched'],
             exchanges=link.n,crc_negative=link.bad,wns_ns=meta['wns'],whs_ns=meta['whs'],
             bit_sha256=meta['bit_sha256'],packets_sha256=sha(folder/'packets.csv'),
             summary_sha256=sha(folder/'summary.json'),jtag_sha256=sha(folder/'jtag.txt'))
    ids=set() if key=='fifo' else {(x['group'],x['id']) for x in result['rows']}
    print(key,folder.name,total,link.n,link.bad,flush=True)
    return row,ids

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--runs',type=Path,default=HERE/'runs')
    ap.add_argument('--partial',action='store_true',help='inspect completed images without creating a final report')
    options=ap.parse_args()
    all_ids=set()
    rows=[]
    for key in ['fifo',*LEGACY.COUNTS]:
        folders=sorted(options.runs.glob('*_'+key))
        if options.partial and (not folders or not (folders[-1]/'summary.json').is_file()):continue
        check(folders,'missing '+key)
        row,ids=audit(folders[-1],key)
        check(not ids&all_ids,'duplicate case')
        all_ids.update(ids)
        rows.append(row)
    if options.partial:return
    check(len(all_ids)==293 and rows[0]['total']==2804,'coverage mismatch')
    with (OUT/'board.csv').open('w',encoding='utf8',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)
    print('PASS 293 legacy case IDs, 2804 new steps,',sum(r['exchanges'] for r in rows),'transactions')
if __name__=='__main__':main()
