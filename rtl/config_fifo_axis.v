`timescale 1ns/1ps
// =============================================================================
// Module : config_fifo_axis
// Purpose: Standard AXI4-Stream CDC / Data FIFO wrapper around config_fifo
//          (FWFT_MODE = 1 internally for 0-cycle read latency and full
//          streaming throughput). Packs {tlast, tuser, tkeep, tdata} cleanly.
// Compatible: Verilog-2001
// =============================================================================
module config_fifo_axis #(
    parameter integer FIFO_ASYNC        = 1,
    parameter integer DATA_WIDTH        = 32,   // Must be multiple of 8
    parameter integer USER_WIDTH        = 1,
    parameter integer DEPTH             = 64,   // Power of 2, >= 4
    parameter integer SYNC_STAGES       = 2,
    parameter integer PROG_FULL_THRESH  = (DEPTH * 3) / 4,
    parameter integer PROG_EMPTY_THRESH = DEPTH / 4,
    parameter         MEM_TYPE          = "AUTO"
) (
    // Slave AXI4-Stream (write clock domain)
    input  wire                          s_axis_aclk,
    input  wire                          s_axis_aresetn,
    input  wire [DATA_WIDTH-1:0]         s_axis_tdata,
    input  wire [(DATA_WIDTH/8)-1:0]     s_axis_tkeep,
    input  wire                          s_axis_tlast,
    input  wire [USER_WIDTH-1:0]         s_axis_tuser,
    input  wire                          s_axis_tvalid,
    output wire                          s_axis_tready,
    output wire                          prog_full,
    output wire [$clog2(DEPTH+1)-1:0]    wr_data_count,

    // Master AXI4-Stream (read clock domain)
    input  wire                          m_axis_aclk,
    input  wire                          m_axis_aresetn,
    output wire [DATA_WIDTH-1:0]         m_axis_tdata,
    output wire [(DATA_WIDTH/8)-1:0]     m_axis_tkeep,
    output wire                          m_axis_tlast,
    output wire [USER_WIDTH-1:0]         m_axis_tuser,
    output wire                          m_axis_tvalid,
    input  wire                          m_axis_tready,
    output wire                          prog_empty,
    output wire [$clog2(DEPTH+1)-1:0]    rd_data_count
);
    localparam integer KEEP_W = DATA_WIDTH / 8;
    // synthesis translate_off
    initial begin
        if (DATA_WIDTH < 8 || DATA_WIDTH % 8 != 0 || USER_WIDTH < 1)
            $fatal(1, "config_fifo_axis: DATA_WIDTH must be whole bytes, USER_WIDTH >= 1");
    end
    // synthesis translate_on
    localparam integer PAY_W  = DATA_WIDTH + KEEP_W + 1 + USER_WIDTH;

    wire [PAY_W-1:0] din_pack   = {s_axis_tuser, s_axis_tlast, s_axis_tkeep, s_axis_tdata};
    wire [PAY_W-1:0] dout_pack;
    wire             fifo_full;
    wire             fifo_valid;
    wire             wr_en      = s_axis_tvalid & ~fifo_full;
    wire             rd_en      = fifo_valid & m_axis_tready;
    wire             wrst_n_eff = (FIFO_ASYNC != 0) ? s_axis_aresetn : (s_axis_aresetn & m_axis_aresetn);

    config_fifo #(
        .FIFO_ASYNC        (FIFO_ASYNC),
        .WRITE_WIDTH       (PAY_W),
        .READ_WIDTH        (PAY_W),
        .WRITE_DEPTH       (DEPTH),
        .FWFT_MODE         (1),
        .SYNC_STAGES       (SYNC_STAGES),
        .PROG_FULL_THRESH  (PROG_FULL_THRESH),
        .PROG_EMPTY_THRESH (PROG_EMPTY_THRESH),
        .MEM_TYPE          (MEM_TYPE),
        .RESET_SYNC_EN     (1)
    ) u_fifo (
        .wclk          (s_axis_aclk),
        .wrst_n        (wrst_n_eff),
        .wr_en         (wr_en),
        .din           (din_pack),
        .full          (fifo_full),
        .almost_full   (),
        .prog_full     (prog_full),
        .wr_ack        (),
        .overflow      (),
        .wr_rst_busy   (),
        .wr_data_count (wr_data_count),
        .rclk          (m_axis_aclk),
        .rrst_n        (m_axis_aresetn),
        .rd_en         (rd_en),
        .dout          (dout_pack),
        .valid         (fifo_valid),
        .empty         (),
        .almost_empty  (),
        .prog_empty    (prog_empty),
        .underflow     (),
        .rd_rst_busy   (),
        .rd_data_count (rd_data_count)
    );

    assign s_axis_tready = ~fifo_full;
    assign m_axis_tvalid = fifo_valid;
    assign {m_axis_tuser, m_axis_tlast, m_axis_tkeep, m_axis_tdata} = dout_pack;

endmodule
