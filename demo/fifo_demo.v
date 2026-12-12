`timescale 1ns/1ps
module fifo_demo(
    input wire sys_clk, sys_rst_n, uart_rxd,
    output wire uart_txd, output wire [3:0] led
);
    wire clk,rst_n,req,wr,done,error;
    wire [15:0] addr;
    wire [31:0] wdata,rdata;
    wire fb,fb_buf,out50,out75,out100,locked,rclk,rrst_n,mclk,mrst_n;
    // 50 MHz x 18 -> 900 MHz VCO. Related 50, 75 and 100 MHz domains.
    PLLE2_BASE #(.CLKIN1_PERIOD(20.0), .CLKFBOUT_MULT(18), .DIVCLK_DIVIDE(1),
       .CLKOUT0_DIVIDE(18), .CLKOUT1_DIVIDE(12), .CLKOUT2_DIVIDE(9)) pll (
       .CLKIN1(sys_clk), .CLKFBIN(fb_buf), .CLKFBOUT(fb), .PWRDWN(1'b0),
       .RST(!sys_rst_n), .LOCKED(locked), .CLKOUT0(out50), .CLKOUT1(out75),
       .CLKOUT2(out100), .CLKOUT3(), .CLKOUT4(), .CLKOUT5());
    BUFG bfb(.I(fb),.O(fb_buf));
    BUFG b50(.I(out50),.O(clk));
    BUFG b75(.I(out75),.O(rclk));
    BUFG b100(.I(out100),.O(mclk));
    demo_reset rm(mclk,sys_rst_n && locked,mrst_n);
    demo_reset rr(rclk,sys_rst_n && locked,rrst_n);
    demo_reset rw(clk,sys_rst_n && locked,rst_n);
    demo_bridge #(.ID(32'h46494631)) bridge (
        .clk(clk),.rst_n(rst_n),.rx(uart_rxd),.tx(uart_txd),
        .req(req),.wr(wr),.addr(addr),.wdata(wdata),.done(done),.error(error),.rdata(rdata));

    // All 32 pairs run on power-up. Results freeze after at most 1024
    // clocks (10.24 us), before the first UART request can arrive. These
    // are timed transfers between related PLL outputs, not false paths.
    wire [1023:0] status;
    matrix_core matrix(mclk,mrst_n,status);
    wire m_read=!wr && addr[15:7]==9'h20 && addr[1:0]==0;
    reg [31:0] m_data;
    reg m_done;
    always @(posedge clk) begin
        m_done<=rst_n && m_read && req;
        m_data<=status[addr[6:2]*32+:32];
    end
    wire b_done,b_error;
    wire [31:0] b_rdata;
    assign done=m_done||b_done;
    assign error=!m_done&&b_error;
    assign rdata=m_done?m_data:b_rdata;
    fifo_backend backend (
        .clk(clk),.rst_n(rst_n),.req(req && !m_read),.wr(wr),.addr(addr),.wdata(wdata),
        .done(b_done),.rdata(b_rdata),.error(b_error),.led(led),
        .rclk(rclk),.rrst_n(rrst_n));
endmodule
