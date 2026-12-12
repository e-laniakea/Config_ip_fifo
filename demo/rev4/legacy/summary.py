"""Tabulate the validated implementations. No serial traffic or measurement inference."""
import csv
import re
import host

def resource(report,label):
    match=re.search(r'^\|\s*'+re.escape(label)+r'\s*\|\s*(\d+)\s*\|',report,re.M)
    return int(match[1]) if match else 0

def main():
    rows=[]
    for key,count in host.COUNTS.items():
        folder=host.HERE/'out'/key
        ident,bit,reference=host.verified(key)
        record=host.load(folder/'manifest.json')
        drc=(folder/'drc.rpt').read_text(errors='replace')
        util=(folder/'utilization.rpt').read_text(errors='replace')
        violations=int(re.search(r'Violations found:\s*(\d+)',drc)[1])
        rows.append(dict(image=key,id_hex=f'{ident:08X}',logical_cases=count,
                         wns_ns=record['wns'],whs_ns=record['whs'],drc=violations,
                         lut=resource(util,'Slice LUTs'),registers=resource(util,'Slice Registers'),
                         ramb18=resource(util,'RAMB18E1'),ramb36=resource(util,'RAMB36E1'),
                         bit_sha256=bit,reference_sha256=reference))
        print(key,count,record['wns'],record['whs'],violations)
    with (host.REF/'implementation.csv').open('w',encoding='utf8',newline='') as f:
        wr=csv.DictWriter(f,fieldnames=rows[0].keys())
        wr.writeheader()
        wr.writerows(rows)
if __name__=='__main__':main()
