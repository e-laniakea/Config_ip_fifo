`timescale 1ns/1ps
// Minimum legal group depth. Force empty reads, full writes, wraparound
// and stalls, then drain. Compare against a sequence of 8-bit lanes.
module fifo_case #(parameter integer ID=0) (output reg done);
    localparam integer RATIO_ID=ID/16, ASYNC=(ID>>3)&1, FWFT=(ID>>2)&1;
    localparam integer MSB=(ID>>1)&1, BRAM=ID&1;
    localparam integer WL=(RATIO_ID>3) ? 1<<(RATIO_ID-3) : 1;
    localparam integer RL=(RATIO_ID<4) ? 1<<RATIO_ID : 1;
    localparam integer WW=WL*8, RW=RL*8, WD=4*RL, RD=4*WL;
    localparam integer NWR=8*WD, NRD=8*RD;
    reg wc=0, other=0, rst_n=0, we=0, re=0;
    wire rc=ASYNC ? other : wc;
    reg [WW-1:0] din;
    wire [RW-1:0] dout;
    wire full, af, pf, ack, ov, wb, empty, ae, pe, valid, uf, rb;
    wire [$clog2(WD+1)-1:0] wcnt;
    wire [$clog2(RD+1)-1:0] rcnt;
    always #5 wc=~wc;
    initial begin
        #0.5;
        forever #(BRAM ? 3 : 7) other=~other;
    end
    config_fifo #(
        .FIFO_ASYNC(ASYNC), .WRITE_WIDTH(WW), .READ_WIDTH(RW), .WRITE_DEPTH(WD),
        .FWFT_MODE(FWFT), .FIRST_WORD_MSB(MSB), .SYNC_STAGES(2+MSB),
        .PROG_FULL_THRESH(WD), .PROG_EMPTY_THRESH(0),
        .MEM_TYPE(BRAM ? "BRAM" : "LUTRAM")
    ) dut (
        .wclk(wc), .rclk(rc), .wrst_n(rst_n), .rrst_n(rst_n),
        .din(din), .wr_en(we), .full(full), .almost_full(af), .prog_full(pf),
        .wr_ack(ack), .overflow(ov), .wr_rst_busy(wb), .wr_data_count(wcnt),
        .dout(dout), .rd_en(re), .empty(empty), .almost_empty(ae), .prog_empty(pe),
        .valid(valid), .underflow(uf), .rd_rst_busy(rb), .rd_data_count(rcnt)
    );

    // With HIGH_PERFORMANCE, only count and threshold reporting may lag
    // by one local clock. Check that every accepted data beat is identical.
    wire [RW-1:0] hdout;
    wire hfull, haf, hpf, hack, hov, hwb, hempty, hae, hpe, hvalid, huf, hrb;
    wire [$clog2(WD+1)-1:0] hwcnt;
    wire [$clog2(RD+1)-1:0] hrcnt;
    reg [$clog2(WD+1)-1:0] prev_w;
    reg [$clog2(RD+1)-1:0] prev_r;
    reg prev_af, prev_pf, prev_ae, prev_pe;
    config_fifo #(
        .FIFO_ASYNC(ASYNC), .WRITE_WIDTH(WW), .READ_WIDTH(RW), .WRITE_DEPTH(WD),
        .FWFT_MODE(FWFT), .FIRST_WORD_MSB(MSB), .SYNC_STAGES(2+MSB),
        .PROG_FULL_THRESH(WD), .PROG_EMPTY_THRESH(0), .HIGH_PERFORMANCE(1),
        .MEM_TYPE(BRAM ? "BRAM" : "LUTRAM")
    ) piped (
        .wclk(wc), .rclk(rc), .wrst_n(rst_n), .rrst_n(rst_n),
        .din(din), .wr_en(we), .full(hfull), .almost_full(haf), .prog_full(hpf),
        .wr_ack(hack), .overflow(hov), .wr_rst_busy(hwb), .wr_data_count(hwcnt),
        .dout(hdout), .rd_en(re), .empty(hempty), .almost_empty(hae), .prog_empty(hpe),
        .valid(hvalid), .underflow(huf), .rd_rst_busy(hrb), .rd_data_count(hrcnt)
    );

    function automatic [7:0] lane(input integer k);
        lane=(k*73 + ID*5 + 17) & 255;
    endfunction
    integer nw=0, nr=0, wi=0, ri=0;
    reg saw_ov=0, saw_uf=0, push, pop, blocked_w, blocked_r;
    reg [RW-1:0] expected;

    always @(negedge wc) begin
        if (rst_n && !wb && !done) begin
            wi=wi+1;
            we=(wi>8 && nw<NWR && wi%11!=0);
            for (integer i=0; i<WL; i=i+1)
                din[(MSB ? WL-1-i : i)*8 +:8]=lane(nw*WL+i);
        end
    end
    always @(negedge rc) begin
        if (rst_n && !rb && !done) begin
            ri=ri+1;
            re=ri<=3 || (ri>150 && ri%5!=1);
        end
    end
    always @(posedge wc) begin
        if (rst_n && !wb && !done) begin
            {prev_w,prev_af,prev_pf}={wcnt,af,pf};
            push=we && !full;
            blocked_w=we && full;
            if (push) nw=nw+1;
            #1;
            if ({hwcnt,haf,hpf} !== {prev_w,prev_af,prev_pf} ||
                {hwb,hfull,hack,hov} !== {wb,full,ack,ov})
                $fatal(1,"%m HIGH_PERFORMANCE write timing");
            if ({ack,ov} !== {push,blocked_w}) $fatal(1,"%m ack/overflow");
            if (wcnt>WD || {full,af,pf} !== {wcnt==WD,wcnt>=WD-1,wcnt==WD})
                $fatal(1,"%m write flags count=%d",wcnt);
            saw_ov=saw_ov | ov;
        end
    end
    always @(posedge rc) begin
        if (rst_n && !rb && !done) begin
            {prev_r,prev_ae,prev_pe}={rcnt,ae,pe};
            pop=re && !empty;
            blocked_r=re && empty;
            for (integer j=0; j<RL; j=j+1)
                expected[(MSB ? RL-1-j : j)*8 +:8]=lane(nr*RL+j);
            if (FWFT && (valid!==!empty || (valid && dout!==expected)))
                $fatal(1,"%m FWFT beat %0d",nr);
            #1;
            if ({hrcnt,hae,hpe} !== {prev_r,prev_ae,prev_pe} ||
                {hrb,hempty,hvalid,huf} !== {rb,empty,valid,uf} ||
                (valid && hdout !== dout))
                $fatal(1,"%m HIGH_PERFORMANCE read timing");
            if (!FWFT && (valid!==pop || (valid && dout!==expected)))
                $fatal(1,"%m standard beat %0d",nr);
            if (pop) nr=nr+1;
            if (nr*RL>nw*WL || nr>NRD) $fatal(1,"%m extra read");
            if (uf!==blocked_r) $fatal(1,"%m underflow");
            saw_uf=saw_uf | uf;
            if (rcnt>RD+FWFT*2 || {ae,pe} !== {rcnt<=1,rcnt==0})
                $fatal(1,"%m read flags count=%d",rcnt);
            // Only completed input groups are visible to the read port.
            if (!ASYNC && rcnt!==(nw*WL/RL - nr)) $fatal(1,"%m occupancy");
        end
    end
    initial begin
        done=0;
        #52 rst_n=1;
        wait(nr==NRD);
        repeat (15) @(negedge rc);
        if (nw!=NWR || {empty,saw_ov,saw_uf}!==3'b111 || wcnt!==0 || rcnt!==0)
            $fatal(1,"%m incomplete nw=%0d nr=%0d ov=%b uf=%b",nw,nr,saw_ov,saw_uf);
        done=1;
    end
endmodule

module fifo_matrix_tb;
    wire [111:0] done;
    for (genvar k=0;k<112;k=k+1) begin : cases
        fifo_case #(.ID(k)) check_case (.done(done[k]));
    end
    initial begin
        wait (&done);
        $display("PASS 224 minimum-depth FIFO cases: 7 ratios x sync/async x Std/FWFT x MSB/LSB x BRAM/LUTRAM x HIGH_PERFORMANCE=0/1");
        $finish;
    end
    initial #30000 $fatal(1,"Timeout done=%h",done);
endmodule
