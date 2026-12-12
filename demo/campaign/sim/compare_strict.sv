`timescale 1ns/1ps
// Logical clock buffers for Icarus only. A latched CE passes one root pulse.
module IBUF(input I,output O); assign O=I; endmodule
module BUFG(input I,output O); assign O=I; endmodule
module BUFGCE(input I,CE,output O);
    reg armed=0;
    always @(negedge I) armed<=CE;
    assign O=I && armed;
endmodule

module strict_bank_test #(parameter integer BANK=0)(input root,ready,output reg done);
    localparam integer N=BANK==3?28:BANK==0?10:9;
    reg [15:0] address;
    async_strict #(.BANK(BANK)) candidate(.sys_clk(root),.sys_rst_n(ready),.uart_rxd(1'b1));
    // Align the origin of the scheduled epoch to t=0 in fifo_case.
    initial begin
        force candidate.reset_n=ready;
        force candidate.addr=address;
        force candidate.req=1'b1;
        force candidate.wr=1'b0;
    end
    function automatic [31:0] mix(input [31:0] old,input is_read,
                                   input [5:0] count,flags,input [63:0] payload);
        reg [31:0] data,hi;
        begin
            hi=payload>>32;
            data=(is_read?32'h52000000:32'h57000000) ^ {count,flags};
            data=data ^ payload[31:0] ^ ((hi<<13)|(hi>>19));
            mix=((old<<7)|(old>>25))+(data ^ 32'h9e3779b9);
        end
    endfunction
    wire [N-1:0] checked;
    for(genvar i=0;i<N;i=i+1)begin: slot
        localparam integer K=BANK==3?i:i*3+BANK;
        localparam integer ID=(K/4)*16+(K%4)*2+8+(BANK==3?0:1);
        wire finished;
        fifo_case #(.ID(ID)) orig(finished);
        reg [31:0] h0=32'h243f6a88 ^ ID,h1=32'h85a308d3 ^ ID;
        integer nt=0;
        reg passed=0;
        assign checked[i]=passed;
`define D candidate.test[i].dut
        always @(posedge orig.wc) if(orig.rst_n && !orig.wb && !finished)begin
            if({orig.we,orig.din}!=={`D.we,`D.din}) $fatal(1,"WR stimulus %d",ID);
            #1;
            h0=mix(h0,0,orig.wcnt,{orig.wb,orig.full,orig.af,orig.pf,orig.ack,orig.ov},0);
            h1=mix(h1,0,orig.hwcnt,{orig.hwb,orig.hfull,orig.haf,orig.hpf,orig.hack,orig.hov},0);
            #0.001;
            if({`D.sig0,`D.sig1}!=={h0,h1}) $fatal(1,"WR signature %d at %t",ID,$time);
            if({orig.wcnt,orig.wb,orig.full,orig.af,orig.pf,orig.ack,orig.ov,
                orig.hwcnt,orig.hwb,orig.hfull,orig.haf,orig.hpf,orig.hack,orig.hov} !==
               {`D.wcnt,`D.wb,`D.full,`D.af,`D.pf,`D.ack,`D.ov,
                `D.hwcnt,`D.hwb,`D.hfull,`D.haf,`D.hpf,`D.hack,`D.hov})
                $fatal(1,"WR flags %d",ID);
        end
        always @(posedge orig.rc) if(orig.rst_n && !orig.rb && !finished)begin
            if(orig.re!==`D.re) $fatal(1,"RD stimulus %d",ID);
            nt=nt+1;
            #1;
            h0=mix(h0,1,orig.rcnt,{orig.rb,orig.empty,orig.ae,orig.pe,orig.valid,orig.uf},
                    orig.valid ? orig.dout : 0);
            h1=mix(h1,1,orig.hrcnt,{orig.hrb,orig.hempty,orig.hae,orig.hpe,orig.hvalid,orig.huf},
                    orig.hvalid ? orig.hdout : 0);
            #0.001;
            if({`D.sig0,`D.sig1}!=={h0,h1}) $fatal(1,"RD signature %d at %t",ID,$time);
            if({orig.rcnt,orig.rb,orig.empty,orig.ae,orig.pe,orig.valid,orig.uf,
                orig.hrcnt,orig.hrb,orig.hempty,orig.hae,orig.hpe,orig.hvalid,orig.huf} !==
               {`D.rcnt,`D.rb,`D.empty,`D.ae,`D.pe,`D.valid,`D.uf,
                `D.hrcnt,`D.hrb,`D.hempty,`D.hae,`D.hpe,`D.hvalid,`D.huf} ||
                (orig.valid && orig.dout!==`D.dout) || (orig.hvalid && orig.hdout!==`D.hdout))
                $fatal(1,"RD data/flags %d",ID);
        end
        initial begin
            @(posedge finished);
            if(`D.finished!==1'b0) $fatal(1,"early finish %d",ID);
            #0.001;
            if(`D.status!=={4'hb,nt[9:0],orig.nw[8:0],orig.nr[8:0]})
                $fatal(1,"END ID=%d status=%h",ID,`D.status);
            $display("MATCH %0d %08x %08x %08x",ID,`D.status,h0,h1);
            passed=1;
        end
`undef D
    end
    task automatic read_check(input [15:0] a,input [31:0] data);
        begin
            @(negedge root); address=a;
            @(posedge root); #0.001;
            if(candidate.done!==1'b1 || candidate.error!==1'b0 || candidate.resp!==data)
                $fatal(1,"bank %d address %h expected %h got %h",BANK,a,data,candidate.resp);
        end
    endtask
    initial begin
        done=0;
        wait(candidate.complete && (&checked));
        read_check('h180,32'h53545231);
        for(integer k=0;k<N;k=k+1)begin
            read_check(4*k,candidate.results[k*32+:32]);
            read_check('h80+4*k,candidate.signatures0[k*32+:32]);
            read_check('h100+4*k,candidate.signatures1[k*32+:32]);
        end
        done=1;
    end
endmodule

module compare_strict;
    reg root=0,ready=0;
    wire [3:0] done;
    initial begin #0 root=1; forever #0.25 root=~root; end
    initial #0.1 ready=1;
    for(genvar b=0;b<4;b=b+1)strict_bank_test #(b) test(root,ready,done[b]);
    initial begin wait(&done); $display("PASS 56 strict pairs");$finish; end
    initial #34000 $fatal(1,"strict replay timeout");
endmodule
