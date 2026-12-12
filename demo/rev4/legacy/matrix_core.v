`timescale 1ns/1ps
// Synchronous subset of tb/sweep/fifo_matrix_tb.sv, clocked at 100 MHz.
// The testbench samples after a #1 delay. Hardware checks the settled
// results at the next rising edge before accepting the next inputs.
module matrix_pair #(parameter integer ID=0)(
    input wire clk,reset_n, output wire [31:0] status);
    localparam integer G=ID/16, F=(ID>>2)&1, M=(ID>>1)&1, B=ID&1;
    localparam integer WL=(G>3) ? 1<<(G-3) : 1, RL=(G<4) ? 1<<G : 1;
    localparam integer WW=WL*8,RW=RL*8,WD=4*RL,RD=4*WL;
    localparam integer WC=$clog2(WD+1),RC=$clog2(RD+1);
    wire [RW-1:0] dout,hdout;
    wire [WW-1:0] din;
    wire [RW-1:0] expected;
    wire full,af,pf,ack,ov,wb,empty,ae,pe,valid,uf,rb;
    wire hfull,haf,hpf,hack,hov,hwb,hempty,hae,hpe,hvalid,huf,hrb;
    wire [WC-1:0] wcnt,hwcnt;
    wire [RC-1:0] rcnt,hrcnt;
    reg [WC+1:0] prevw;
    reg [RC+1:0] prevr;
    reg [9:0] ticks;
    reg [8:0] nw,nr;
    reg [3:0] mw,tail;
    reg [2:0] mr;
    reg [7:0] wbase,rbase;
    reg [RW-1:0] prior_expected;
    reg past,wp,rp,bw,br,saw_over,saw_under,bad,finished;
    wire active=reset_n && !wb && !rb && !finished && tail!=14;
    // Ticks stay zero while either port is busy. Use synchronous sources on WE.
    wire we=!finished && tail!=14 && ticks>=8 && nw<8*WD && mw!=10;
    wire re=active && (ticks<3 || (ticks>=150 && mr!=0));
    wire push=we&&!full,pop=re&&!empty;
    genvar k;
    generate
        for(k=0;k<WL;k=k+1)begin: encode
            assign din[(M ? WL-1-k : k)*8+:8]=wbase+73*k;
        end
        for(k=0;k<RL;k=k+1)begin: decode
            assign expected[(M ? RL-1-k : k)*8+:8]=rbase+73*k;
        end
    endgenerate
    config_fifo #(.FIFO_ASYNC(0),.WRITE_WIDTH(WW),.READ_WIDTH(RW),.WRITE_DEPTH(WD),
        .FWFT_MODE(F),.FIRST_WORD_MSB(M),.SYNC_STAGES(2+M),.PROG_FULL_THRESH(WD),
        .PROG_EMPTY_THRESH(0),.MEM_TYPE(B ? "BRAM":"LUTRAM")) standard (
        .wclk(clk),.rclk(clk),.wrst_n(reset_n),.rrst_n(reset_n),
        .din(din),.wr_en(we),.full(full),.almost_full(af),.prog_full(pf),.wr_ack(ack),
        .overflow(ov),.wr_rst_busy(wb),.wr_data_count(wcnt),.dout(dout),.rd_en(re),
        .empty(empty),.almost_empty(ae),.prog_empty(pe),.valid(valid),.underflow(uf),
        .rd_rst_busy(rb),.rd_data_count(rcnt));
    config_fifo #(.FIFO_ASYNC(0),.WRITE_WIDTH(WW),.READ_WIDTH(RW),.WRITE_DEPTH(WD),
        .FWFT_MODE(F),.FIRST_WORD_MSB(M),.SYNC_STAGES(2+M),.PROG_FULL_THRESH(WD),
        .PROG_EMPTY_THRESH(0),.HIGH_PERFORMANCE(1),.MEM_TYPE(B ? "BRAM":"LUTRAM")) piped (
        .wclk(clk),.rclk(clk),.wrst_n(reset_n),.rrst_n(reset_n),
        .din(din),.wr_en(we),.full(hfull),.almost_full(haf),.prog_full(hpf),.wr_ack(hack),
        .overflow(hov),.wr_rst_busy(hwb),.wr_data_count(hwcnt),.dout(hdout),.rd_en(re),
        .empty(hempty),.almost_empty(hae),.prog_empty(hpe),.valid(hvalid),.underflow(huf),
        .rd_rst_busy(hrb),.rd_data_count(hrcnt));
    wire [11:0] used=(nw*WL/RL)-nr;
    wire err_w=({hwcnt,haf,hpf}!=prevw || {hwb,hfull,hack,hov}!={wb,full,ack,ov} ||
        {ack,ov}!={wp,bw} || wcnt>WD || {full,af,pf}!={wcnt==WD,wcnt>=WD-1,wcnt==WD});
    wire err_r=({hrcnt,hae,hpe}!=prevr || {hrb,hempty,hvalid,huf}!={rb,empty,valid,uf} ||
        (valid && hdout!=dout) || uf!=br || nr*RL>nw*WL || nr>8*RD ||
        rcnt>RD+F*2 || {ae,pe}!={rcnt<=1,rcnt==0} || rcnt!=used ||
        (!F && (valid!=rp || (valid && dout!=prior_expected))));
    wire fw_err=F && (valid!=!empty || (valid && dout!=expected));
    wire final_err=(!empty || !saw_over || !saw_under || nw!=8*WD || nr!=8*RD || wcnt!=0 || rcnt!=0);
    assign status={finished,bad,saw_over,saw_under,ticks,nw,nr};
    always @(posedge clk) begin
        if(!reset_n || wb || rb) begin
            ticks<=0;mw<=0;mr<=0;nw<=0;nr<=0;tail<=0;
            wbase<=ID*5+17;rbase<=ID*5+17;past<=0;bad<=0;finished<=0;
            saw_over<=0;saw_under<=0;
        end else if(!finished) begin
            if(past && (err_w || err_r)) bad<=1;
            if(tail==14 || &ticks) begin
                finished<=1;
                if(final_err || &ticks) bad<=1;
            end else begin
                if(fw_err) bad<=1;
                if(nr==8*RD) tail<=tail+1'b1;
                past<=1;prevw<={wcnt,af,pf};prevr<={rcnt,ae,pe};prior_expected<=expected;
                wp<=push;rp<=pop;bw<=we&&full;br<=re&&empty;
                if(ov) saw_over<=1;
                if(uf) saw_under<=1;
                ticks<=ticks+1'b1;
                mw<=mw==10?0:mw+1'b1;
                mr<=mr==4?0:mr+1'b1;
                if(push)begin nw<=nw+1'b1;wbase<=wbase+73*WL;end
                if(pop)begin nr<=nr+1'b1;rbase<=rbase+73*RL;end
            end
        end
    end
endmodule

// For G=0 use all four memory/order combinations per read mode.
// For G=1..6 run LUTRAM only. Both HP values run side by side.
module matrix_core(input wire clk, reset_n, output wire [1023:0] status);
    genvar k;
    generate for(k=0;k<32;k=k+1)begin: pairs
        localparam integer ID=(k<8)?k:(((k-8)/4+1)*16+(k%4)*2);
        matrix_pair #(.ID(ID)) pair(clk,reset_n,status[k*32+:32]);
    end endgenerate
endmodule
