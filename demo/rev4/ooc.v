`timescale 1ns/1ps
// Exercise both lane selection directions in 32-bit x 1024 BRAM banks.
module fifo_rev4_ooc(
    input wire wclk,rclk,wrst_n,rrst_n,
    output wire [63:0] wide,
    output wire [31:0] narrow,
    output wire [1:0] full,empty,valid,wr_ack
);
    // Local launch FFs give the tools real sources and routed clock paths.
    // An unplaced OOC port cannot model the upstream data/clock skew.
    reg [63:0] din = 64'hcac3_31ab_4ad8_7201;
    reg [7:0] consumer = 8'hc5;
    always @(posedge wclk) din <= {din[62:0],din[63]^din[62]^din[60]^din[59]};
    always @(posedge rclk) consumer <= {consumer[6:0],consumer[7]^consumer[5]^consumer[4]^consumer[3]};
    wire [1:0] wr_en = din[41:40] ^ din[19:18];
    wire [1:0] rd_en = consumer[2:1];
    config_fifo #(.WRITE_WIDTH(32),.READ_WIDTH(64),.WRITE_DEPTH(2048),
        .MEM_TYPE("BRAM"),.FWFT_MODE(1),.HIGH_PERFORMANCE(1)) packer (
        .wclk(wclk),.rclk(rclk),.wrst_n(wrst_n),.rrst_n(rrst_n),
        .wr_en(wr_en[0]),.rd_en(rd_en[0]),.din(din[31:0]),.dout(wide),
        .full(full[0]),.empty(empty[0]),.valid(valid[0]),.wr_ack(wr_ack[0]));
    config_fifo #(.WRITE_WIDTH(64),.READ_WIDTH(32),.WRITE_DEPTH(1024),
        .MEM_TYPE("BRAM"),.FWFT_MODE(0),.HIGH_PERFORMANCE(0)) unpacker (
        .wclk(wclk),.rclk(rclk),.wrst_n(wrst_n),.rrst_n(rrst_n),
        .wr_en(wr_en[1]),.rd_en(rd_en[1]),.din(din),.dout(narrow),
        .full(full[1]),.empty(empty[1]),.valid(valid[1]),.wr_ack(wr_ack[1]));
endmodule
