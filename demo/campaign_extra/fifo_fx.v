`timescale 1ns/1ps
// Replay the edge order from a passing reference simulation on real FIFO RTL.
// Pulses use BUFGCE, never logic gates. Gaps are transport time, not DUT clocks.
// In particular, a simultaneous pair is always clocked on ONE root edge.
module fifo_fx1(input wire sys_clk,sys_rst_n,uart_rxd,output wire uart_txd,output wire [3:0] led);
    fx_top #(1) u(sys_clk,sys_rst_n,uart_rxd,uart_txd,led);
endmodule
module fifo_fx2(input wire sys_clk,sys_rst_n,uart_rxd,output wire uart_txd,output wire [3:0] led);
    fx_top #(2) u(sys_clk,sys_rst_n,uart_rxd,uart_txd,led);
endmodule

module fx_top #(parameter integer IMAGE=1)
 (input wire sys_clk,sys_rst_n,uart_rxd,output wire uart_txd,output wire [3:0] led);
    wire clk,root,rst_n,wc,rc,req,wr,done,error;
    wire [15:0] addr;
    wire [31:0] wdata,rdata;
    wire [1:0] ce;
`ifdef __ICARUS__
    assign clk=sys_clk;
    reg [1:0] cen=0;
    always @(negedge clk) cen<=ce;
    assign wc=clk & cen[0];
    assign rc=clk & cen[1];
`else
    IBUF clk_in (.I(sys_clk),.O(root));
    BUFG main_buf (.I(root),.O(clk));
    BUFGCE wr_buf (.I(root),.CE(ce[0]),.O(wc));
    BUFGCE rd_buf (.I(root),.CE(ce[1]),.O(rc));
`endif
    demo_reset reset(clk,sys_rst_n,rst_n);
    demo_bridge #(.ID(32'h46584530+IMAGE)) bridge (
        .clk(clk),.rst_n(rst_n),.rx(uart_rxd),.tx(uart_txd),
        .req(req),.wr(wr),.addr(addr),.wdata(wdata),.done(done),.error(error),.rdata(rdata));
    fx_controller #(IMAGE) replay (clk,rst_n,wc,rc,ce,req,wr,addr,wdata,done,error,rdata,led);
endmodule

module fx_controller #(parameter integer IMAGE=1)
 (input wire clk,rst_n,wc,rc,output reg [1:0] ce,input wire req,wr,
  input wire [15:0] addr,input wire [31:0] wdata,
  output reg done,error,output reg [31:0] rdata,output wire [3:0] led);
    reg [255:0] din;
    reg [5:0] slot;
    reg [3:0] pins;
    reg [31:0] events;
    reg [2:0] left,phase;
    reg [31:0] steps,checked;
    reg [31:0] hash[0:8];
    wire [287:0] response;
    reg [287:0] sample;
    generate
        if(IMAGE==1) begin : g1
            fx_bank1 bank(wc,rc,slot,pins,din,response);
        end else begin : g2
            fx_bank2 bank(wc,rc,slot,pins,din,response);
        end
    endgenerate
    assign led={rst_n,steps[6:4]};
    integer n;
    always @(posedge clk) begin
        ce<=0;
        done<=0;
        error<=0;
        if(!rst_n) begin
            slot<=63; pins<=0; phase<=0; left<=0; events<=0;
            steps<=0; checked<=0; din<=0; rdata<=0;
            for(n=0;n<9;n=n+1) hash[n]<=0;
        end else if(phase==0) begin
            if(req) begin
                done<=1;
                rdata<=0;
                if(wr) begin
                    if(addr==0) begin
                        slot<=wdata[5:0]; pins<=0; din<=0;
                        steps<=0; checked<=0;
                        for(n=0;n<9;n=n+1) hash[n]<=0;
                    end else if(addr[15:5]==11'h2) begin
                        din[addr[4:2]*32+:32]<=wdata;
                    end else if(addr[15:9]==7'h08) begin
                        // 1000h + 4*control. Set low data and step one event.
                        din[31:0]<=wdata;
                        events<={25'b0,addr[8:2]}; left<=1; phase<=1; done<=0;
                    end else if(addr[15:4]==12'h200) begin
                        // 2000h + 4*(length-1). Up to four events on unchanged data.
                        events<=wdata; left<=1+{1'b0,addr[3:2]}; phase<=1; done<=0;
                    end else error<=1;
                end else begin
                    if(addr==0) rdata<={26'b0,slot};
                    else if(addr==4) rdata<=steps;
                    else if(addr==8) rdata<=checked;
                    else if(addr>=16'h80 && addr<=16'ha0) rdata<=hash[addr[5:2]];
                    else error<=1;
                end
            end
        end else case(phase)
            1: begin pins<=events[3:0]; phase<=2; end
            2: begin sample<=response; phase<=3; end
            3: begin
                if(events[6]) begin
                    // Nine independent order-sensitive 32-bit signatures.
                    // Preserve the lane index even when many words are zero.
                    for(n=0;n<9;n=n+1)
                        hash[n]<={hash[n][24:0],hash[n][31:25]} + (sample[n*32+:32] ^ (32'h9e3779b9+n));
                    checked<=checked+1;
                end
                ce<=events[5:4];
                phase<=4;
            end
            4: begin
                steps<=steps+1;
                events<=events>>8;
                left<=left-1;
                phase<=5;
            end
            default: begin
                if(left!=0) phase<=1;
                else begin phase<=0; done<=1; end
            end
        endcase
    end
endmodule

module fx_fifo #(
    parameter A=1,W=32,R=32,D=64,F=1,S=2,M=1,MEM="AUTO",H=0,
              PF=D*3/4,PE=(D*W/R)/4,RS=1
)(input wire wc,rc,sel,input wire [3:0] pins,input wire [255:0] din, output wire [287:0] response);
    wire [R-1:0] data;
    wire [$clog2(D+1)-1:0] wr_cnt;
    wire [$clog2(W*D/R+1)-1:0] rd_cnt;
    wire [8:0] w9=wr_cnt, r9=rd_cnt;
    wire full,af,pf,ack,ov,wb,empty,ae,pe,v,un,rb;
    config_fifo #(
        .FIFO_ASYNC(A),.WRITE_WIDTH(W),.READ_WIDTH(R),.WRITE_DEPTH(D),
        .FWFT_MODE(F),.SYNC_STAGES(S),.FIRST_WORD_MSB(M),.MEM_TYPE(MEM),
        .HIGH_PERFORMANCE(H),.PROG_FULL_THRESH(PF),.PROG_EMPTY_THRESH(PE),.RESET_SYNC_EN(RS)
    ) dut (
        .wclk(wc),.rclk(rc),.wrst_n(sel & pins[0]),.rrst_n(sel & pins[1]),
        .wr_en(pins[2]),.rd_en(pins[3]),.din(din[W-1:0]),.dout(data),
        .full(full),.almost_full(af),.prog_full(pf),.wr_ack(ack),.overflow(ov),
        .wr_rst_busy(wb),.empty(empty),.almost_empty(ae),.prog_empty(pe),.valid(v),
        .underflow(un),.rd_rst_busy(rb),.wr_data_count(wr_cnt),.rd_data_count(rd_cnt));
    wire [31:0] flags={2'b0,w9,r9,full,af,pf,ack,ov,wb,empty,ae,pe,v,un,rb};
    wire [255:0] payload=v ? data : {R{1'b0}};
    assign response = sel ? {flags,payload} : 288'b0;
endmodule

module fx_axis #(parameter A=1,W=16,U=2,D=4,S=2,H=0,MEM="AUTO")
(input wire wc,rc,sel,input wire [3:0] pins,input wire [255:0] din, output wire [287:0] response);
    localparam K=W/8;
    wire [W-1:0] data;
    wire [K-1:0] keep;
    wire [U-1:0] user_bits;
    wire last,ready,v,pf,pe;
    wire [$clog2(D+1)-1:0] wr_cnt,rd_cnt;
    wire [8:0] w9=wr_cnt,r9=rd_cnt;
    config_fifo_axis #(
        .FIFO_ASYNC(A),.DATA_WIDTH(W),.USER_WIDTH(U),.DEPTH(D),
        .SYNC_STAGES(S),.HIGH_PERFORMANCE(H),.MEM_TYPE(MEM)
    ) dut (
        .s_axis_aclk(wc),.s_axis_aresetn(sel & pins[0]),
        .s_axis_tdata(din[W-1:0]),.s_axis_tkeep(din[W+:K]),.s_axis_tlast(din[W+K]),
        .s_axis_tuser(din[W+K+1+:U]),.s_axis_tvalid(pins[2]),.s_axis_tready(ready),
        .m_axis_aclk(A ? rc : wc),.m_axis_aresetn(sel & pins[1]),
        .m_axis_tdata(data),.m_axis_tkeep(keep),.m_axis_tlast(last),.m_axis_tuser(user_bits),
        .m_axis_tvalid(v),.m_axis_tready(pins[3]),.prog_full(pf),.prog_empty(pe),
        .wr_data_count(wr_cnt),.rd_data_count(rd_cnt));
    wire [31:0] flags={2'b0,w9,r9,8'b0,ready,pf,pe,v};
    wire [255:0] payload=v ? {user_bits,last,keep,data} : 0;
    assign response = sel ? {flags,payload} : 288'b0;
endmodule
