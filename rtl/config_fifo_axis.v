`timescale 1ns/1ps
// =============================================================================
// Module : config_fifo_axis
// Purpose: Standard AXI4-Stream CDC / Data FIFO wrapper around config_fifo
//          Standard core + held RAM response + registered AXI output.
//          Full throughput, same DEPTH+2 capacity as the FWFT core.
//          Either reset flushes the core. Only M reset may withdraw a beat
//          already offered on M. Reset M as well for a full packet abort.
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
    parameter         MEM_TYPE          = "AUTO",
    parameter integer HIGH_PERFORMANCE  = 0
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
    localparam integer CNT_W  = $clog2(DEPTH+1);

    wire [PAY_W-1:0] din_pack   = {s_axis_tuser, s_axis_tlast, s_axis_tkeep, s_axis_tdata};
    wire [PAY_W-1:0] dout_pack;
    wire [CNT_W-1:0] core_count;
    wire             fifo_full;
    wire             fifo_empty;
    wire             rd_busy;
    // The core admits a write only when not full. Do not feed asynchronous
    // busy through TVALID to a block RAM control input. Overflow is unused.
    wire             wr_en      = s_axis_tvalid;
    wire             wrst_n_eff = (FIFO_ASYNC != 0) ? s_axis_aresetn : (s_axis_aresetn & m_axis_aresetn);
    wire             mclk       = (FIFO_ASYNC != 0) ? m_axis_aclk : s_axis_aclk;
    wire             m_rst_n;

    fifo_rst_sync #(.STAGES(SYNC_STAGES)) u_mrst_sync (
        .clk         (mclk),
        .async_rst_n (m_axis_aresetn),
        .sync_rst_n  (m_rst_n),
        .rst_busy    ()
    );

    // The core's registered RAM output holds its value when rd_en is low.
    // A response may stay there until the AXI slot becomes free. Issuing
    // the next read on that same edge avoids a bubble even after a stall.
    reg             ram_pending;
    reg             m_valid;
    reg [PAY_W-1:0] m_payload;
    wire            slot_free = ~m_valid | m_axis_tready;
    wire            rd_en = ~fifo_empty & (~ram_pending | slot_free);

    config_fifo #(
        .FIFO_ASYNC        (FIFO_ASYNC),
        .WRITE_WIDTH       (PAY_W),
        .READ_WIDTH        (PAY_W),
        .WRITE_DEPTH       (DEPTH),
        .FWFT_MODE         (0),
        .SYNC_STAGES       (SYNC_STAGES),
        .PROG_FULL_THRESH  (PROG_FULL_THRESH),
        .PROG_EMPTY_THRESH (PROG_EMPTY_THRESH),
        .MEM_TYPE          (MEM_TYPE),
        .RESET_SYNC_EN     (1),
        .HIGH_PERFORMANCE  (HIGH_PERFORMANCE)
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
        .valid         (),
        .empty         (fifo_empty),
        .almost_empty  (),
        .prog_empty    (),
        .underflow     (),
        .rd_rst_busy   (rd_busy),
        .rd_data_count (core_count)
    );

    // rd_busy asserts on either reset, then deasserts synchronously to
    // mclk. An unpresented RAM response belongs to the flushed queue.
    always @(posedge mclk or posedge rd_busy) begin
        if (rd_busy)
            ram_pending <= 1'b0;
        else if (slot_free || !ram_pending)
            ram_pending <= rd_en;
    end

    // No reset selector or combinational bypass on the AXI output. Under
    // backpressure the payload and VALID are independent of S reset.
    always @(posedge mclk or negedge m_rst_n) begin
        if (!m_rst_n)
            m_valid <= 1'b0;
        else if (slot_free)
            m_valid <= ram_pending;
    end
    always @(posedge mclk) begin
        if (slot_free && ram_pending)
            m_payload <= dout_pack;
    end

    // Match the core status latency. The count includes both read slots,
    // with a separate reset for each so an M beat survives S-only reset.
    wire [1:0] extra_count;
    generate
        if (HIGH_PERFORMANCE != 0) begin : G_STATUS_PIPE
            // Thermometer code of the delayed occupancy. A pending beat
            // alone becomes the presented beat on this edge. Its count
            // must therefore be in the M-owned bit immediately. S reset
            // may clear a second, unpresented beat only.
            reg second_q, first_q;
            always @(posedge mclk or posedge rd_busy) begin
                if (rd_busy) second_q <= 1'b0;
                else         second_q <= ram_pending && m_valid;
            end
            always @(posedge mclk or negedge m_rst_n) begin
                if (!m_rst_n) first_q <= 1'b0;
                else          first_q <= m_valid || ram_pending;
            end
            assign extra_count = {1'b0, second_q} + {1'b0, first_q};
        end else begin : G_STATUS_NOW
            assign extra_count = {1'b0, ram_pending} + {1'b0, m_valid};
        end
    endgenerate

    assign rd_data_count = core_count + {{(CNT_W-2){1'b0}}, extra_count};
    assign prog_empty = (rd_data_count <= PROG_EMPTY_THRESH);
    assign s_axis_tready = ~fifo_full;
    assign m_axis_tvalid = m_valid;
    assign {m_axis_tuser, m_axis_tlast, m_axis_tkeep, m_axis_tdata} = m_payload;

endmodule
