`timescale 1ns/1ps
module fifo_rev4(input wire sys_clk,sys_rst_n,uart_rxd,
                 output wire uart_txd,output wire [3:0] led);
    wire clk,root,rst_n,wc,rc,req,wr,done,error;
    wire [15:0] addr;
    wire [31:0] wdata,rdata;
    wire [1:0] ce;
`ifdef __ICARUS__
    assign clk=sys_clk;
    reg [1:0] enabled=0;
    always @(negedge clk) enabled<=ce;
    assign wc=clk & enabled[0];
    assign rc=clk & enabled[1];
`else
    IBUF input_clk(.I(sys_clk),.O(root));
    BUFG main_buf(.I(root),.O(clk));
    BUFGCE wr_buf(.I(root),.CE(ce[0]),.O(wc));
    BUFGCE rd_buf(.I(root),.CE(ce[1]),.O(rc));
`endif
    demo_reset reset(clk,sys_rst_n,rst_n);
    demo_bridge #(.ID(32'h46494638)) bridge(
        .clk(clk),.rst_n(rst_n),.rx(uart_rxd),.tx(uart_txd),
        .req(req),.wr(wr),.addr(addr),.wdata(wdata),.done(done),.error(error),.rdata(rdata));
    fifo_rev4_ctrl engine(clk,rst_n,wc,rc,ce,req,wr,addr,wdata,done,error,rdata,led);
endmodule

module fifo_rev4_ctrl(input wire clk,rst_n,wc,rc,output reg [1:0] ce,
    input wire req,wr,input wire [15:0] addr,input wire [31:0] wdata,
    output reg done,error,output reg [31:0] rdata,output wire [3:0] led);
    reg [16:0] stim;
    reg [2:0] slot,phase;
    reg [10:0] seqno;
    wire [41:0] results[0:7];
    reg [41:0] sample;
    for(genvar n=0;n<8;n=n+1) begin : profiles
        // Reset unselected profiles. Selection changes only in common reset.
        wire [16:0] pins = slot==n ? stim : 17'b0;
        fifo_rev4_pair #(.SLOT(n)) pair(wc,rc,pins,results[n]);
    end
    assign led={rst_n,slot};
    always @(posedge clk) begin
        done<=0;error<=0;ce<=0;
        if(!rst_n) begin
            seqno<=0;slot<=0;phase<=0;stim<=0;sample<=0;rdata<=0;
        end else if(phase==0) begin
            if(req) begin
                done<=1;
                rdata<=0;
                if(wr) begin
                    case(addr)
                        0: begin slot<=wdata[2:0];stim<=0;seqno<=0;sample<=0;end
                        4: begin stim<=wdata[16:0];phase<=1;done<=0;end
                        default: error<=1;
                    endcase
                end else case(addr)
                    0: rdata<={29'd0,slot};
                    8: rdata<={seqno,sample[20:0]};
                    12: rdata<={seqno,sample[41:21]};
                    16: rdata<={15'd0,stim};
                    default: error<=1;
                endcase
            end
        end else case(phase)
            1: phase<=2;                       // settle data and asynchronous reset
            2: begin ce<=stim[1:0];phase<=3;end
            3: phase<=4;                       // requested rising edge(s)
            4: phase<=5;
            default: begin
                sample<=results[slot];seqno<=seqno+1'b1;
                phase<=0;done<=1;
            end
        endcase
    end
endmodule
