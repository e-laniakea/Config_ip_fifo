`timescale 1ns/1ps
module sync_batch #(parameter integer BANK=0)(
input wire sys_clk,sys_rst_n,uart_rxd,output wire uart_txd,output wire [3:0] led);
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
    demo_bridge #(.ID(32'h46445330+BANK)) ctl(clk,reset_n,uart_rxd,uart_txd,req,wr,addr,wdata,done,error,resp);
    wire [255:0] results;
    wire [7:0] pass;
    genvar i;
    for(i=0;i<8;i=i+1)begin: test
        localparam integer K=i*3+BANK;
        localparam integer ID=(1+(K/4))*16+(K%4)*2+1;
        matrix_pair #(.ID(ID)) dut(c100,reset100,results[i*32+:32]);
        assign pass[i]=results[i*32+28+:4]==11;
    end
    assign led={&pass,1'b1,BANK[1:0]};
    always @(posedge clk)begin
        done<=reset_n && req;
        error<=wr || addr>28 || |addr[1:0];
        resp<=results[addr[4:2]*32+:32];
    end
endmodule
