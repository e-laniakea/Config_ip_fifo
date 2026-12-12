`timescale 1ns/1ps
// Same 32 pairs as the original FIFO demo, with an independent image ID.
module sync_base(input wire sys_clk,sys_rst_n,uart_rxd,output wire uart_txd,output wire [3:0] led);
    wire clk,c100,fb,fb0,c0,c1,lck,reset_n,reset100;
    PLLE2_BASE #(.CLKIN1_PERIOD(20),.CLKFBOUT_MULT(20),.CLKOUT0_DIVIDE(20),.CLKOUT1_DIVIDE(10)) pll
      (.CLKIN1(sys_clk),.CLKFBIN(fb),.CLKFBOUT(fb0),.RST(!sys_rst_n),.PWRDWN(1'b0),.LOCKED(lck),.CLKOUT0(c0),.CLKOUT1(c1));
    BUFG f(.I(fb0),.O(fb)); BUFG b(.I(c0),.O(clk)); BUFG a(.I(c1),.O(c100));
    demo_reset rr(clk,sys_rst_n&&lck,reset_n);
    demo_reset rs(c100,sys_rst_n&&lck,reset100);
    wire req,wr;
    wire [15:0] addr;
    wire [31:0] wdata;
    reg done,error;
    reg [31:0] resp;
    demo_bridge #(.ID(32'h46445333)) ctl(clk,reset_n,uart_rxd,uart_txd,req,wr,addr,wdata,done,error,resp);
    wire [1023:0] results;
    wire [31:0] pass;
    matrix_core baseline(c100,reset100,results);
    for(genvar i=0;i<32;i=i+1) begin : checks
        assign pass[i]=results[i*32+28+:4]==11;
    end
    assign led={&pass,3'b111};
    always @(posedge clk) begin
        done<=reset_n && req;
        error<=wr || addr>124 || |addr[1:0];
        resp<=results[addr[6:2]*32+:32];
    end
endmodule
