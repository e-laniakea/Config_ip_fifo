"""Run original ModelSim regressions without modifying their testbenches or source files."""
from pathlib import Path
import argparse
import os
import re
import shutil
import subprocess
from configurations import configurations

# Observers only in scratch copies. Log both rising edges, including
# coincident edges. Reset changes must survive gaps between clock edges.
NATIVE = """
    wire [8:0] fx_w = wr_data_count, fx_r = rd_data_count;
    wire [31:0] fx_status = {2'b0,fx_w,fx_r,full,almost_full,prog_full,wr_ack,
        overflow,wr_rst_busy,empty,almost_empty,prog_empty,valid,underflow,rd_rst_busy};
    wire [3:0] fx_pins = {rd_en,wr_en,rrst_n,wrst_n};
    wire [255:0] fx_in = din;
    wire [255:0] fx_out = valid ? dout : 0;
"""
AXIS = """
    wire [8:0] fx_w = wr_data_count, fx_r = rd_data_count;
    wire [31:0] fx_status = {2'b0,fx_w,fx_r,8'b0,s_axis_tready,prog_full,prog_empty,m_axis_tvalid};
    wire [3:0] fx_pins = {m_axis_tready,s_axis_tvalid,m_axis_aresetn,s_axis_aresetn};
    wire [255:0] fx_in = din_pack;
    wire [255:0] fx_out = m_axis_tvalid ? {m_axis_tuser,m_axis_tlast,m_axis_tkeep,m_axis_tdata} : 0;
"""
MONITOR = """
    integer fx_fd, fx_case;
    initial begin
        if (!$value$plusargs("fx=%d",fx_case)) $fatal(1,"missing case index");
        fx_fd=$fopen($sformatf("trace_%0d_%m.txt",fx_case),"w");
        if(!fx_fd) $fatal(1,"cannot open trace file");
    end
    always @(posedge WC)
        $fdisplay(fx_fd,"%0.0f W %b %h %h %h",$realtime*1000,fx_pins,fx_in,fx_status,fx_out);
    always @(posedge RC)
        if(FIFO_ASYNC) $fdisplay(fx_fd,"%0.0f R %b %h %h %h",$realtime*1000,fx_pins,fx_in,fx_status,fx_out);
    always @(WR or RR)
        if(fx_fd) $fdisplay(fx_fd,"%0.0f E %b",$realtime*1000,{RR,WR});
"""


def monitor(axis):
    vars = ('s_axis_aclk','m_axis_aclk','s_axis_aresetn','m_axis_aresetn') if axis else (
        'wclk','rclk','wrst_n','rrst_n')
    text = MONITOR
    for key,value in zip(('WC','RC','WR','RR'),vars):
        text = re.sub(r'\b'+key+r'\b',value,text)
    return (AXIS if axis else NATIVE) + text


def run(ip, out, image):
    out.mkdir(parents=True,exist_ok=True)
    gcc=Path(os.getenv('FIFO_GCC_BIN', 'C:/Qt/Tools/mingw730_64/bin'))
    if (gcc/'gcc.exe').exists():
        os.environ['PATH']=str(gcc)+os.pathsep+os.environ['PATH']
    uvm = Path(shutil.which('vlog')).resolve().parents[1]/'verilog_src/uvm-1.2/src'
    cases = list(configurations(ip,image))
    targets = {}
    for i,case in enumerate(cases):
        targets.setdefault((case['top'],case['args']),i)
    with (out/'command.log').open('w') as log:
        def command(*args):
            print(*args,flush=True)
            subprocess.run(args,check=True,cwd=out,stdout=log,stderr=subprocess.STDOUT)
        if not (out/'work').exists():
            command('vlib','work')
        rtl = []
        for source in sorted((ip/'rtl').glob('*.v')):
            text = source.read_text(encoding='utf-8-sig')
            if source.stem in ('config_fifo','config_fifo_axis'):
                p = text.rindex('endmodule')
                text = text[:p]+monitor(source.stem.endswith('axis'))+text[p:]
            (out/source.name).write_text(text,encoding='utf8')
            rtl.append(source.name)
        command('vlog','-sv',*rtl)
        if image==2:
            command('vlog','-sv','+define+UVM_NO_DPI','+incdir+'+uvm.as_posix(),
                    uvm/'uvm_pkg.sv',*(ip/'tb/uvm'/(s+'.sv') for s in ('fifo_if','fifo_uvm_pkg','uvm_tb_top')))
        else:
            command('vlog','-sv',*(ip/'tb/sweep'/(s+'.sv') for s in ('sweep_tb','axis_tb','axis_reset_tb')))
        lines = ['onerror {quit -code 1 -force}', 'onbreak {resume}']
        for (top,args),i in targets.items():
            lines.extend((f'echo FXBEGIN_{i}',f'vsim -onfinish stop work.{top} {args} +fx={i}',
                          'run -all','quit -sim',f'echo FXEND_{i}'))
        (out/'capture.do').write_text('\n'.join(lines+['quit -force'])+'\n',encoding='ascii')
        command('vsim','-c','-do','do capture.do')
    validate(ip,out,image)


def validate(ip,out,image):
    log = (out/'command.log').read_text(errors='replace')
    for i,case in enumerate(configurations(ip,image)):
        if case['instance']!='dut':
            continue
        body = log.split(f'FXBEGIN_{i}\n')[-1].split(f'FXEND_{i}\n')[0]
        patterns = [r'PASS '] if image==1 else [r'\[PASS\].*PASSED',r'UVM_ERROR\s*:\s*0',r'UVM_FATAL\s*:\s*0']
        if f'FXEND_{i}\n' not in log or not all(re.search(p,body) for p in patterns) or re.search(
                r'FIFO_ASSERT|\*\* (Error|Fatal)|UVM_(FATAL|ERROR)\s*:\s*[1-9]',body):
            raise ValueError(f"{i} {case['id']} did not pass, see {out/'command.log'}")
    print('PASS reference model',image,flush=True)


if __name__=='__main__':
    p = argparse.ArgumentParser()
    p.add_argument('ip',type=Path)
    p.add_argument('out',type=Path)
    p.add_argument('image',type=int,choices=(1,2))
    opt = p.parse_args()
    run(opt.ip.resolve(),opt.out.resolve(),opt.image)
