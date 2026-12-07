`timescale 1ns/1ps
// =============================================================================
// Module : fifo_mem
// Purpose: Synchronous Simple Dual-Port (SDP) asymmetric/symmetric FIFO RAM.
//          Uses registered read on posedge rclk (1-cycle read latency) so
//          Vivado cleanly infers RAMB18E1/RAMB36E1 Block RAM when USE_BRAM=1,
//          or Distributed LUT-RAM + output FF when USE_BRAM=0.
//          Asymmetric lane packing defaults to MSB-first (FIRST_WORD_MSB=1),
//          matching Xilinx FIFO Generator (PG057) and asyn_fifo_20260802.
// Compatible: Verilog-2001
// =============================================================================
module fifo_mem #(
    parameter integer WRITE_WIDTH    = 32,
    parameter integer READ_WIDTH     = 32,
    parameter integer GROUP_WIDTH    = 32,
    parameter integer LANE_WIDTH     = 32,
    parameter integer BANK_COUNT     = 1,
    parameter integer ADDR_WIDTH     = 6,
    parameter integer WRITE_SUB_W    = 1,
    parameter integer READ_SUB_W     = 1,
    parameter integer USE_BRAM       = 1,
    parameter integer FIRST_WORD_MSB = 1
) (
    input  wire                    wclk,
    input  wire                    wr_en,
    input  wire [ADDR_WIDTH-1:0]   waddr,
    input  wire [WRITE_SUB_W-1:0]  wsub,
    input  wire [WRITE_WIDTH-1:0]  wdata,

    input  wire                    rclk,
    input  wire                    rd_en,
    input  wire [ADDR_WIDTH-1:0]   raddr,
    input  wire [READ_SUB_W-1:0]   rsub,
    output wire [READ_WIDTH-1:0]   rdata
);
    localparam integer DEPTH = 1 << ADDR_WIDTH;

    wire [GROUP_WIDTH-1:0] group_rdata;

    genvar bk;
    generate
        for (bk = 0; bk < BANK_COUNT; bk = bk + 1) begin : G_BANK
            wire                  bank_we;
            wire [LANE_WIDTH-1:0] bank_wdata;
            wire [LANE_WIDTH-1:0] bank_rdata;

            if (WRITE_WIDTH == GROUP_WIDTH) begin : G_WIDE_W
                assign bank_we = wr_en;
                if (FIRST_WORD_MSB != 0) begin : G_W_MSB
                    assign bank_wdata = wdata[GROUP_WIDTH - 1 - bk*LANE_WIDTH -: LANE_WIDTH];
                end else begin : G_W_LSB
                    assign bank_wdata = wdata[bk*LANE_WIDTH +: LANE_WIDTH];
                end
            end else begin : G_NARROW_W
                localparam [WRITE_SUB_W-1:0] BK_IDX = bk[WRITE_SUB_W-1:0];
                assign bank_we    = wr_en && (wsub == BK_IDX);
                assign bank_wdata = wdata;
            end

            if (USE_BRAM != 0) begin : G_BRAM
                (* ram_style = "block" *) reg [LANE_WIDTH-1:0] mem [0:DEPTH-1];
                reg [LANE_WIDTH-1:0] rdata_q;

                always @(posedge wclk) begin
                    if (bank_we)
                        mem[waddr] <= bank_wdata;
                end

                always @(posedge rclk) begin
                    if (rd_en)
                        rdata_q <= mem[raddr];
                end

                assign bank_rdata = rdata_q;
            end else begin : G_LUTRAM
                (* ram_style = "distributed" *) reg [LANE_WIDTH-1:0] mem [0:DEPTH-1];
                reg [LANE_WIDTH-1:0] rdata_q;

                always @(posedge wclk) begin
                    if (bank_we)
                        mem[waddr] <= bank_wdata;
                end

                always @(posedge rclk) begin
                    if (rd_en)
                        rdata_q <= mem[raddr];
                end

                assign bank_rdata = rdata_q;
            end

            if (FIRST_WORD_MSB != 0) begin : G_R_MSB
                assign group_rdata[GROUP_WIDTH - 1 - bk*LANE_WIDTH -: LANE_WIDTH] = bank_rdata;
            end else begin : G_R_LSB
                assign group_rdata[bk*LANE_WIDTH +: LANE_WIDTH] = bank_rdata;
            end
        end
    endgenerate

    generate
        if (READ_WIDTH == GROUP_WIDTH) begin : G_WIDE_R
            assign rdata = group_rdata;
        end else begin : G_NARROW_R
            reg [READ_SUB_W-1:0] rsub_q;
            always @(posedge rclk) begin
                if (rd_en)
                    rsub_q <= rsub;
            end

            if (FIRST_WORD_MSB != 0) begin : G_NR_MSB
                assign rdata = group_rdata[GROUP_WIDTH - 1 - rsub_q*READ_WIDTH -: READ_WIDTH];
            end else begin : G_NR_LSB
                assign rdata = group_rdata[rsub_q*READ_WIDTH +: READ_WIDTH];
            end
        end
    endgenerate

endmodule
