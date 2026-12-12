`timescale 1ns/1ps
// Original FIFO matrix edge schedule, scaled to one 50 MHz tick per 0.5 ns.
// Preserve rising-edge order and per-domain stimulus; not a speed test.
module strict_pair #(parameter integer ID=8)(
    input wire clk,wc,rc,reset_n,check_w,check_r,fall_r,
    output wire [31:0] status, output reg [31:0] sig0,sig1);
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
    reg wp,rp,bw,br,saw_over,saw_under,bad,finished,w_active,r_active,bad_fw;
    // wt stays zero while write reset is active. Avoid direct busy-to-WE paths.
    wire we=!finished && wt>=8 && nw<8*WD && mw!=10;
    wire re=reset_n && !rb && !finished && (ticks<3 || (ticks>=150 && mr!=0));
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
    wire [12:0] consumed=nr*RL,accepted=nw*WL;
    wire err_w=({hwcnt,haf,hpf}!=prevw || {hwb,hfull,hack,hov}!={wb,full,ack,ov} ||
        {ack,ov}!={wp,bw} || wcnt>WD || {full,af,pf}!={wcnt==WD,wcnt>=WD-1,wcnt==WD});
    wire err_r=({hrcnt,hae,hpe}!=prevr || {hrb,hempty,hvalid,huf}!={rb,empty,valid,uf} ||
        (valid && hdout!=dout) || uf!=br || consumed>accepted || nr>8*RD ||
        rcnt>RD+F*2 || {ae,pe}!={rcnt<=1,rcnt==0} ||
        (!F && (valid!=rp || (valid && dout!=prior_expected))) || bad_fw);
    wire fw_err=F && (valid!=!empty || (valid && dout!=expected));
    wire final_err=(!empty || !saw_over || !saw_under || nw!=8*WD || nr!=8*RD || wcnt!=0 || rcnt!=0);
    assign status={finished,bad,saw_over,saw_under,ticks,nw,nr};

    // Capture pre-edge values for the post-edge timing and data assertions.
    always @(posedge wc) begin
        w_active<=reset_n && !wb && !finished;
        if(!reset_n || wb) begin
            wt<=0;mw<=0;nw<=0;wbase<=ID*5+17;
        end else if(!finished) begin
            wt<=wt+1'b1;
            prevw<={wcnt,af,pf};wp<=push;bw<=we&&full;
            mw<=mw==10?0:mw+1'b1;
            if(push)begin nw<=nw+1'b1;wbase<=wbase+73*WL;end
        end
    end
    always @(posedge rc)begin
        r_active<=reset_n && !rb && !finished;
        if(!reset_n || rb) begin
            ticks<=0;mr<=0;nr<=0;tail<=0;rbase<=ID*5+17;
        end else if(!finished) begin
            bad_fw<=fw_err;
            if(nr==8*RD) tail<=tail+1'b1;
            prevr<={rcnt,ae,pe};prior_expected<=expected;rp<=pop;br<=re&&empty;
            ticks<=ticks+1'b1;
            mr<=mr==4?0:mr+1'b1;
            if(pop)begin nr<=nr+1'b1;rbase<=rbase+73*RL;end
        end
    end

    // Separate HP signatures over every post-edge result. Flag/data mismatches
    // are also checked directly above, independently of these compact reports.
    wire [5:0] w6=wcnt,hw6=hwcnt,r6=rcnt,hr6=hrcnt;
    wire [63:0] p0=valid ? dout : 0,p1=hvalid ? hdout : 0;
    wire [31:0] w0={8'h57,12'b0,w6,wb,full,af,pf,ack,ov};
    wire [31:0] w1={8'h57,12'b0,hw6,hwb,hfull,haf,hpf,hack,hov};
    wire [31:0] r0={8'h52,12'b0,r6,rb,empty,ae,pe,valid,uf} ^ p0[31:0] ^ {p0[50:32],p0[63:51]};
    wire [31:0] r1={8'h52,12'b0,hr6,hrb,hempty,hae,hpe,hvalid,huf} ^ p1[31:0] ^ {p1[50:32],p1[63:51]};
    wire sample_w=check_w && w_active;
    wire sample_r=check_r && r_active;
    // All three clocks originate at a single pad. These are timed paths.
    // Pulses never coincide. Check two root ticks after each rising edge,
    // corresponding to the #1 sample point in the original testbench.
    always @(posedge clk) begin
        if(!reset_n) begin
            bad<=0;finished<=0;saw_over<=0;saw_under<=0;
            sig0<=32'h243f6a88 ^ ID;sig1<=32'h85a308d3 ^ ID;
        end else if(!finished) begin
            if(sample_w) begin
                if(err_w) bad<=1;
                if(ov) saw_over<=1;
            end
            if(sample_r) begin
                if(err_r) bad<=1;
                if(uf) saw_under<=1;
            end
            if(sample_w || sample_r) begin
                sig0<={sig0[24:0],sig0[31:25]} + ((sample_w ? w0 : r0) ^ 32'h9e3779b9);
                sig1<={sig1[24:0],sig1[31:25]} + ((sample_w ? w1 : r1) ^ 32'h9e3779b9);
            end
            // The first falling edge follows the last pop. Fourteen more
            // rising edges and their falls complete repeat(15) @(negedge rc).
            if(fall_r && tail==14) begin
                finished<=1;
                if(final_err) bad<=1;
            end
            if((&ticks) || (&wt) || (sample_w && sample_r)) begin
                finished<=1;bad<=1;
            end
        end
    end
endmodule

module strict_scheduler #(parameter integer B=1)(
    input wire clk,reset_n,output wire gate_w,gate_r,release_n,check_w,check_r,fall_r,complete);
    reg [4:0] wtimer,rtimer;
    reg [6:0] power;
    reg [16:0] finish;
    reg [1:0] post_w,post_r;
    assign gate_w=wtimer==0;
    assign gate_r=rtimer==0;
    assign release_n=power==104;
    assign check_w=post_w[1];
    assign check_r=post_r[1];
    assign fall_r=rtimer==(B?6:14);
    assign complete=finish[16];
    always @(posedge clk)begin
        if(!reset_n)begin
            power<=0;wtimer<=9;rtimer<=B?6:14;finish<=0;
            post_w<=0;post_r<=0;
        end else begin
            if(power<104)power<=power+1'b1;
            if(!finish[16]) finish<=finish+1'b1;
            wtimer<=gate_w?19:wtimer-1'b1;
            rtimer<=gate_r?(B?11:27):rtimer-1'b1;
            post_w<={post_w[0],gate_w};post_r<={post_r[0],gate_r};
        end
    end
endmodule

module async_strict #(parameter integer BANK=0)(
input wire sys_clk,sys_rst_n,uart_rxd,output wire uart_txd,output wire [3:0] led);
    localparam integer N=(BANK==3)?28:((BANK==0)?10:9);
    wire reset_n,wc,rc,pad,clk;
    wire gate_w,gate_r,release_n,check_w,check_r,fall_r,complete;
    IBUF ib(.I(sys_clk),.O(pad));
    BUFG bg(.I(pad),.O(clk));
    demo_reset rr(clk,sys_rst_n,reset_n);
    strict_scheduler #(.B(BANK!=3)) timing(clk,reset_n,gate_w,gate_r,release_n,check_w,check_r,fall_r,complete);
    BUFGCE wg(.I(pad),.CE(gate_w),.O(wc));
    BUFGCE rg(.I(pad),.CE(gate_r),.O(rc));
    wire req,wr;
    wire [15:0] addr; wire [31:0] wdata;
    reg done,error;
    reg [31:0] resp;
    demo_bridge #(.ID(32'h46445430+BANK)) ctl(clk,reset_n,uart_rxd,uart_txd,req,wr,addr,wdata,done,error,resp);
    wire [N*32-1:0] results,signatures0,signatures1;
    wire [N-1:0] pass;
    genvar i;
    for(i=0;i<N;i=i+1)begin: test
        localparam integer K=(BANK==3)?i:i*3+BANK;
        localparam integer ID=(K/4)*16+(K%4)*2+8+(BANK==3?0:1);
        strict_pair #(.ID(ID)) dut(clk,wc,rc,release_n,check_w,check_r,fall_r,
            results[i*32+:32],signatures0[i*32+:32],signatures1[i*32+:32]);
        assign pass[i]=results[i*32+28+:4]==11;
    end
    assign led={&pass,complete,BANK[1:0]};
    always @(posedge clk)begin
        done<=reset_n && req;
        error<=!complete || wr || addr[1:0]!=0 || (addr!=16'h180 &&
               (addr[15:7]>2 || addr[6:2]>=N));
        case(addr[8:7])
            0:resp<=results[addr[6:2]*32+:32];
            1:resp<=signatures0[addr[6:2]*32+:32];
            2:resp<=signatures1[addr[6:2]*32+:32];
            default:resp<=32'h53545231;
        endcase
    end
endmodule
