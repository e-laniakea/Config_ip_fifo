"""Validate and summarize the OOC routed CDC examples in check_cdc.tcl."""
import csv
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def parse(name, bits):
    base = ROOT/'build/cdc_reports'/name
    def read(suffix):
        return base.with_suffix('.'+suffix+'.rpt').read_text(errors='replace')
    route = read('route')
    if not re.search(r'nets with routing errors\.*\s*:\s*0\s*:', route):
        raise RuntimeError(f'Routing errors or missing summary for {name}')
    summary, details = read('skew').split('\n2. Bus Skew Report Per Constraint\n--',1)
    endpoint_counts = list(map(int, re.findall(r'Endpoints:\s+(\d+)', details)))
    if endpoint_counts != [bits, bits]:
        raise RuntimeError(f'{name}: expected {bits} endpoints per direction, got {endpoint_counts}')
    skew = {}
    for direction, limit, actual, slack in re.findall(
            r'u_sync_(w2r|r2w)/[^\n]*\n\s+(?:Slow|Fast)\s+([\d.]+)\s+([\d.]+)\s+([-\d.]+)', summary):
        if float(limit) != 7 or float(slack) < 0 or float(actual) > 7:
            raise RuntimeError(f'{name}: {direction} skew failed')
        skew[direction + '_ns'] = actual
    if len(skew) != 2:
        raise RuntimeError(f'{name}: missing skew constraints')
    timing = re.search(r'WNS\(ns\)[^\n]*WHS\(ns\)[^\n]*\n[ -]+\n\s*([-\d.]+)(?:\s+\S+){3}\s+([-\d.]+)', read('routed'))
    if not timing or min(map(float,timing.groups())) < 0:
        raise RuntimeError(f'{name}: check routed timing')
    cdc = read('cdc')
    warnings = dict(re.findall(r'^(CDC-\d+)\s+Warning\s+(\d+)', cdc, re.M))
    if re.search(r'^CDC-\d+\s+Critical', cdc, re.M) or set(warnings) - {'CDC-6','CDC-15'}:
        raise RuntimeError(f'{name}: review CDC report')
    return {'top_depth':name, 'bits_per_direction':bits, 'skew_limit_ns':7, **skew,
            'wns_ns':timing[1], 'whs_ns':timing[2], 'CDC-6':warnings.get('CDC-6',0),
            'CDC-15':warnings.get('CDC-15',0)}


if __name__ == '__main__':
    rows = [parse(name,bits) for name,bits in
            [('config_fifo_64',7), ('config_fifo_axis_64',7), ('config_fifo_axis_512',10)]]
    with (ROOT/'results/route_metrics.csv').open('w',newline='') as out:
        data = csv.DictWriter(out,fieldnames=list(rows[0]))
        data.writeheader()
        data.writerows(rows)
    for row in rows:
        print(row)
