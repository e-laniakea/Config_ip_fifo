"""Obtain simulator and hardware parameters from the source regression list."""
from pathlib import Path
import re


def configurations(ip, image):
    used = {}
    def case(group, name, top, instance, config, args):
        slot = used.setdefault(config, len(used))
        return dict(group='FIFO_'+group, id=name, top=top, instance=instance,
                    slot=slot, config=config, args=args)
    if image == 1:
        for line in (ip/'results/sweep_summary.txt').read_text().splitlines():
            if not line.startswith("PASS async="):
                continue
            d = dict(re.findall(r"(\w+)=\s*(\S+)", line))
            a, w, depth, f, st, m, msb = (d[k] for k in ("async","W","D","fwft","sync","mem","msb"))
            width, read = map(int,w.split("->"))
            name = f"A{a}-{w}-D{depth}-F{f}-S{st}-{m}-M{msb}"
            cfg = f'fx_fifo #({a},{width},{read},{depth},{f},{st},{msb},"{m}")'
            args = (f'-gFIFO_ASYNC={a} -gWRITE_WIDTH={width} -gREAD_WIDTH={read} -gWRITE_DEPTH={depth}'
                    f' -gFWFT_MODE={f} -gSYNC_STAGES={st} -gFIRST_WORD_MSB={msb} -gUSE_BRAM={int(m=="BRAM")}')
            yield case('SWEEP', name, 'sweep_tb', 'dut', cfg, args)
        for inst,cfg in [
            ('dut','fx_axis #(1,32,4,32,2,0,"BRAM")'),
            ('dut_sync','fx_axis #(0,32,4,16,2,0,"LUTRAM")'),
            ('dut_nosync','fx_fifo #(0,16,16,16,0,2,1,"AUTO",0,12,4,0)')]:
            yield case('SWEEP','AXIS','axis_tb',inst,cfg,'')
        for a in range(2):
            for hp in range(2):
                for s in (2,3):
                    yield case('AXIS',f'A{a}-H{hp}-S{s}', 'axis_reset_tb','dut',
                               f'fx_axis #({a},16,2,4,{s},{hp},"AUTO")',
                               f'-gFIFO_ASYNC={a} -gHIGH_PERFORMANCE={hp} -gSYNC_STAGES={s}')
    else:
        for line in (ip/'scripts/run_uvm.ps1').read_text(encoding="utf-8-sig").splitlines():
            if not line.lstrip().startswith('Invoke-UvmCase "'):
                continue
            _,test,a,w,r,d,f,pf,pe,msb,m = line.split()
            test = test.strip('"')
            mem = 'BRAM' if m=='$MetricsFile' else 'AUTO'
            name = test[5:-5].replace('pdf_case','Case').replace('stress_flags','Flags')
            for hp in (0,1):
                args = (f'-gFIFO_ASYNC={a} -gWRITE_WIDTH={w} -gREAD_WIDTH={r} -gWRITE_DEPTH={d} '
                        f'-gFWFT_MODE={f} -gSYNC_STAGES=2 -gFIRST_WORD_MSB={msb} -gUSE_BRAM={int(mem=="BRAM")} '
                        f'-gPROG_FULL_THRESH={pf} -gPROG_EMPTY_THRESH={pe} -gUSE_LUTRAM=0 '
                        f'-gHIGH_PERFORMANCE={hp} +UVM_TESTNAME={test}')
                if mem=='BRAM':
                    args += ' +METRICS_FILE=depth.csv'
                yield case('UVM',f'{name}-{w}x{r}-F{f}-H{hp}', 'uvm_tb_top','dut',
                           f'fx_fifo #({a},{w},{r},{d},{f},2,{msb},"{mem}",{hp},{pf},{pe})',args)


def render(ip):
    code = ['// Generated from the original regression configurations by configurations.py.',
            '\x60timescale 1ns/1ps']
    for image in (1,2):
        slots = {t['slot']:t['config'] for t in configurations(ip,image)}
        code += [f'module fx_bank{image}(input wire wc,rc, input wire [5:0] slot,',
                 ' input wire [3:0] pins, input wire [255:0] din, output wire [287:0] response);']
        for index,cfg in slots.items():
            code += [f'    wire [287:0] y{index};',f"    {cfg} u{index}(wc,rc,slot==6'd{index},pins,din,y{index});"]
        code += ['    assign response = ' + ' |\n                      '.join(f'y{i}' for i in slots) + ';',
                 'endmodule']
    Path(__file__).with_name('fx_banks.v').write_text('\n'.join(code)+'\n', encoding='ascii')


if __name__ == '__main__':
    import sys
    render(Path(sys.argv[1]))
