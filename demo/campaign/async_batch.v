`timescale 1ns/1ps
// Original FIFO matrix edge schedule, scaled to one 50 MHz tick per 0.5 ns.
// Preserve rising-edge order and per-domain stimulus; not a speed test.
module dual_pair #(parameter integer ID=8)(
    input wire wc,rc,reset_n, output wire [31:0] status);
    localparam integer G=ID/16,F=(ID>>2)&1,M=(ID>>1)&1,B=ID&1;
    localparam integer WL=(G>3)?1<<(G-3):1,RL=(G<4)?1<<G:1;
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
    reg [10:0] wt;
    reg [8:0] nw,nr;
    reg [3:0] mw,tail;
    reg [2:0] mr;
    reg [7:0] wbase,rbase;
    reg [RW-1:0] prior_expected;
    reg wp,rp,bw,br,saw_over,saw_under,badw,badr,finished;
    wire we=reset_n && !wb && wt>=8 && nw<8*WD && mw!=10;
    wire re=reset_n && !rb && !finished && tail!=14 && (ticks<3 || (ticks>=150 && mr!=0));
    wire push=we&&!full,pop=re&&!empty;
    genvar k;
    generate
        for(k=0;k<WL;k=k+1)begin: encode
            assign din[(M?WL-1-k:k)*8+:8]=wbase+73*k;
        end
        for(k=0;k<RL;k=k+1)begin: decode
            assign expected[(M?RL-1-k:k)*8+:8]=rbase+73*k;
        end
    endgenerate
    config_fifo #(.FIFO_ASYNC(1),.WRITE_WIDTH(WW),.READ_WIDTH(RW),.WRITE_DEPTH(WD),
        .FWFT_MODE(F),.FIRST_WORD_MSB(M),.SYNC_STAGES(2+M),.PROG_FULL_THRESH(WD),
        .PROG_EMPTY_THRESH(0),.MEM_TYPE(B ? "BRAM":"LUTRAM")) standard (
        .wclk(wc),.rclk(rc),.wrst_n(reset_n),.rrst_n(reset_n),
        .din(din),.wr_en(we),.full(full),.almost_full(af),.prog_full(pf),.wr_ack(ack),
        .overflow(ov),.wr_rst_busy(wb),.wr_data_count(wcnt),.dout(dout),.rd_en(re),
        .empty(empty),.almost_empty(ae),.prog_empty(pe),.valid(valid),.underflow(uf),
        .rd_rst_busy(rb),.rd_data_count(rcnt));
    config_fifo #(.FIFO_ASYNC(1),.WRITE_WIDTH(WW),.READ_WIDTH(RW),.WRITE_DEPTH(WD),
        .FWFT_MODE(F),.FIRST_WORD_MSB(M),.SYNC_STAGES(2+M),.PROG_FULL_THRESH(WD),
        .PROG_EMPTY_THRESH(0),.HIGH_PERFORMANCE(1),.MEM_TYPE(B ? "BRAM":"LUTRAM")) piped (
        .wclk(wc),.rclk(rc),.wrst_n(reset_n),.rrst_n(reset_n),
        .din(din),.wr_en(we),.full(hfull),.almost_full(haf),.prog_full(hpf),.wr_ack(hack),
        .overflow(hov),.wr_rst_busy(hwb),.wr_data_count(hwcnt),
        .dout(hdout),.rd_en(re),.empty(hempty),.almost_empty(hae),.prog_empty(hpe),
        .valid(hvalid),.underflow(huf),.rd_rst_busy(hrb),.rd_data_count(hrcnt));
    wire err_w=({hwcnt,haf,hpf}!=prevw || {hwb,hfull,hack,hov}!={wb,full,ack,ov} ||
        {ack,ov}!={wp,bw} || wcnt>WD || {full,af,pf}!={wcnt==WD,wcnt>=WD-1,wcnt==WD});
    wire err_r=({hrcnt,hae,hpe}!=prevr || {hrb,hempty,hvalid,huf}!={rb,empty,valid,uf} ||
        (valid && hdout!=dout) || uf!=br || nr>8*RD ||
        rcnt>RD+F*2 || {ae,pe}!={rcnt<=1,rcnt==0} ||
        (!F && (valid!=rp || (valid && dout!=prior_expected))));
    wire fw_err=F && (valid!=!empty || (valid && dout!=expected));
    // Read only after both counters and all flags have settled.
    assign status={finished && (&wt),badw||badr,saw_over,saw_under,ticks,nw,nr};
    always @(posedge wc) begin
        if(!reset_n || wb) begin
            wt<=0;mw<=0;nw<=0;wbase<=ID*5+17;badw<=0;saw_over<=0;
        end else if(!(&wt)) begin
            wt<=wt+1'b1;
            if(wt!=0 && err_w) badw<=1;
            if(wt==2046 && (!saw_over || nw!=8*WD || wcnt!=0)) badw<=1;
            prevw<={wcnt,af,pf};wp<=push;bw<=we&&full;
            if(ov) saw_over<=1;
            mw<=mw==10?0:mw+1'b1;
            if(push)begin nw<=nw+1'b1;wbase<=wbase+73*WL;end
        end
    end
    always @(posedge rc)begin
        if(!reset_n || rb) begin
            ticks<=0;mr<=0;nr<=0;tail<=0;rbase<=ID*5+17;badr<=0;finished<=0;saw_under<=0;
        end else if(!finished) begin
            if(ticks!=0 && err_r) badr<=1;
            if(tail==14 || &ticks) begin
                finished<=1;
                if(!empty || !saw_under || nr!=8*RD || rcnt!=0 || &ticks) badr<=1;
            end else begin
                if(fw_err) badr<=1;
                if(nr==8*RD) tail<=tail+1'b1;
                prevr<={rcnt,ae,pe};prior_expected<=expected;rp<=pop;br<=re&&empty;
                if(uf) saw_under<=1;
                ticks<=ticks+1'b1;
                mr<=mr==4?0:mr+1'b1;
                if(pop)begin nr<=nr+1'b1;rbase<=rbase+73*RL;end
            end
        end
    end
endmodule

module async_batch #(parameter integer BANK=0)(
input wire sys_clk,sys_rst_n,uart_rxd,output wire uart_txd,output wire [3:0] led);
    localparam integer N=(BANK==3)?28:((BANK==0)?10:9);
    wire reset_n,wc,rc;
    wire pad,clk;
    IBUF ib(.I(sys_clk),.O(pad));
    BUFG bg(.I(pad),.O(clk));
    demo_reset rr(clk,sys_rst_n,reset_n);
    reg [4:0] wtimer,rtimer;
    reg [6:0] power;
    reg [16:0] finish;
    always @(posedge clk)begin
        if(!reset_n)begin
            power<=0;wtimer<=9;rtimer<=(BANK==3)?14:6;finish<=0;
        end else begin
            if(power<104)power<=power+1'b1;
            if(!finish[16]) finish<=finish+1'b1;
            wtimer<=wtimer==0?19:wtimer-1'b1;
            rtimer<=rtimer==0?((BANK==3)?27:11):rtimer-1'b1;
        end
    end
    BUFGCE wg(.I(pad),.CE(wtimer==0),.O(wc));
    BUFGCE rg(.I(pad),.CE(rtimer==0),.O(rc));
    wire req,wr;
    wire [15:0] addr; wire [31:0] wdata;
    reg done,error;
    reg [31:0] resp;
    demo_bridge #(.ID(32'h41535930+BANK)) ctl(clk,reset_n,uart_rxd,uart_txd,req,wr,addr,wdata,done,error,resp);
    wire [N*32-1:0] results;
    wire [N-1:0] pass;
    genvar i;
    for(i=0;i<N;i=i+1)begin: test
        localparam integer K=(BANK==3)?i:i*3+BANK;
        localparam integer ID=(K/4)*16+(K%4)*2+8+(BANK==3?0:1);
        dual_pair #(.ID(ID)) dut(wc,rc,power==104,results[i*32+:32]);
        assign pass[i]=results[i*32+28+:4]==11;
    end
    assign led={&pass,finish[16],BANK[1:0]};
    always @(posedge clk)begin
        done<=reset_n && req;
        error<=!finish[16] || wr || addr>=4*N || |addr[1:0];
        resp<=results[addr[6:2]*32+:32];
    end
endmodule
