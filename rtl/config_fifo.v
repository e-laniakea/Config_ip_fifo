`timescale 1ns/1ps
// =============================================================================
// Module : config_fifo
// Purpose: Production-grade configurable Synchronous / Asynchronous FIFO IP
//          following Clifford E. Cummings' SNUG 2002 Rev 1.2 Gray Style #2
//          CDC architecture with FPGA Block-RAM / LUT-RAM inference, optional
//          First-Word-Fall-Through (FWFT), asymmetric widths (1:1, 1:2, 1:4,
//          1:8 in either direction), reset synchronization with rst_busy
//          safety gating, programmable thresholds, and exact domain counts.
//
// Parameters:
//   FIFO_ASYNC          : 1 = Dual-clock async (Gray CDC), 0 = Single-clock sync
//   WRITE_WIDTH         : Write data width in bits
//   READ_WIDTH          : Read data width in bits (ratio 1, 2, 4, or 8)
//   WRITE_DEPTH         : Write-side depth in words (group depth power of 2, >= 4)
//   FWFT_MODE           : 0 = Standard (1-cycle read latency), 1 = FWFT (0-cycle)
//   SYNC_STAGES         : CDC Gray synchronizer flip-flops (>= 2)
//   PROG_FULL_THRESH    : Programmable full assertion threshold (write words)
//   PROG_EMPTY_THRESH   : Programmable empty assertion threshold (read words)
//   MEM_TYPE            : "AUTO" | "BRAM" | "LUTRAM"
//   BRAM_THRESHOLD_BITS : Total bits threshold when MEM_TYPE == "AUTO"
//   FIRST_WORD_MSB      : Asymmetric word packing (1 = MSB-first [Xilinx PG057], 0 = LSB-first)
//   RESET_SYNC_EN       : 1 = Async-assert/sync-deassert reset synchronizer + rst_busy
//
// Compatible: Verilog-2001 / Vivado / ModelSim / Icarus Verilog
// =============================================================================
module config_fifo #(
    parameter integer FIFO_ASYNC          = 1,
    parameter integer WRITE_WIDTH         = 32,
    parameter integer READ_WIDTH          = 32,
    parameter integer WRITE_DEPTH         = 64,
    parameter integer FWFT_MODE           = 0,
    parameter integer SYNC_STAGES         = 2,
    parameter integer PROG_FULL_THRESH    = (WRITE_DEPTH * 3) / 4,
    parameter integer PROG_EMPTY_THRESH   = ((WRITE_WIDTH * WRITE_DEPTH) / READ_WIDTH) / 4,
    parameter         MEM_TYPE            = "AUTO",
    parameter integer BRAM_THRESHOLD_BITS = 4096,
    parameter integer FIRST_WORD_MSB      = 1,
    parameter integer RESET_SYNC_EN       = 1,
    // Adds one local cycle to count, almost and programmable flags only.
    parameter integer HIGH_PERFORMANCE    = 0
) (
    // Write clock domain
    input  wire                                                        wclk,
    input  wire                                                        wrst_n,
    input  wire                                                        wr_en,
    input  wire [WRITE_WIDTH-1:0]                                      din,
    output wire                                                        full,
    output wire                                                        almost_full,
    output wire                                                        prog_full,
    output wire                                                        wr_ack,
    output wire                                                        overflow,
    output wire                                                        wr_rst_busy,
    output wire [$clog2(WRITE_DEPTH+1)-1:0]                            wr_data_count,

    // Read clock domain (in FIFO_ASYNC=0 mode, rclk/rrst_n are ignored; wclk/wrst_n drive all)
    input  wire                                                        rclk,
    input  wire                                                        rrst_n,
    input  wire                                                        rd_en,
    output wire [READ_WIDTH-1:0]                                       dout,
    output wire                                                        valid,
    output wire                                                        empty,
    output wire                                                        almost_empty,
    output wire                                                        prog_empty,
    output wire                                                        underflow,
    output wire                                                        rd_rst_busy,
    output wire [$clog2((WRITE_WIDTH*WRITE_DEPTH)/READ_WIDTH + 1)-1:0] rd_data_count
);
    // -------------------------------------------------------------------------
    // Derived geometry
    // -------------------------------------------------------------------------
    localparam integer READ_DEPTH   = (WRITE_WIDTH * WRITE_DEPTH) / READ_WIDTH;
    localparam integer GROUP_WIDTH  = (WRITE_WIDTH >= READ_WIDTH) ? WRITE_WIDTH : READ_WIDTH;
    localparam integer LANE_WIDTH   = (WRITE_WIDTH <= READ_WIDTH) ? WRITE_WIDTH : READ_WIDTH;
    localparam integer WRITE_RATIO  = GROUP_WIDTH / WRITE_WIDTH;
    localparam integer READ_RATIO   = GROUP_WIDTH / READ_WIDTH;
    localparam integer BANK_COUNT   = GROUP_WIDTH / LANE_WIDTH;
    localparam integer GROUP_DEPTH  = WRITE_DEPTH / WRITE_RATIO;
    localparam integer ADDR_WIDTH   = $clog2(GROUP_DEPTH);
    localparam integer WRITE_SUB_W  = (WRITE_RATIO > 1) ? $clog2(WRITE_RATIO) : 1;
    localparam integer READ_SUB_W   = (READ_RATIO > 1)  ? $clog2(READ_RATIO)  : 1;
    localparam integer RD_CNT_W     = $clog2(READ_DEPTH + 1);
    localparam integer TOTAL_BITS   = WRITE_WIDTH * WRITE_DEPTH;
    localparam integer USE_BRAM     = (MEM_TYPE == "BRAM")   ? 1 :
                                      (MEM_TYPE == "LUTRAM") ? 0 :
                                      ((TOTAL_BITS >= BRAM_THRESHOLD_BITS) ? 1 : 0);

    // synthesis translate_off
    initial begin
        if (WRITE_WIDTH <= 0 || READ_WIDTH <= 0 || WRITE_DEPTH <= 0)
            $fatal(1, "config_fifo: widths and depth must be positive");
        if ((WRITE_WIDTH * WRITE_DEPTH) != (READ_WIDTH * READ_DEPTH))
            $fatal(1, "config_fifo: WRITE_WIDTH*WRITE_DEPTH must be divisible by READ_WIDTH");
        if ((GROUP_WIDTH % LANE_WIDTH) != 0)
            $fatal(1, "config_fifo: wider width must be an integer multiple of narrower width");
        if (!(BANK_COUNT == 1 || BANK_COUNT == 2 || BANK_COUNT == 4 || BANK_COUNT == 8))
            $fatal(1, "config_fifo: supported width ratios are 1, 2, 4, and 8 (got %0d)", BANK_COUNT);
        if ((GROUP_DEPTH < 4) || ((GROUP_DEPTH & (GROUP_DEPTH - 1)) != 0))
            $fatal(1, "config_fifo: GROUP_DEPTH (%0d) must be a power of two and >= 4", GROUP_DEPTH);
        if (SYNC_STAGES < 2)
            $fatal(1, "config_fifo: SYNC_STAGES (%0d) must be >= 2", SYNC_STAGES);
        if (HIGH_PERFORMANCE != 0 && HIGH_PERFORMANCE != 1)
            $fatal(1, "config_fifo: HIGH_PERFORMANCE must be 0 or 1");
        if (PROG_FULL_THRESH < 1 || PROG_FULL_THRESH > WRITE_DEPTH)
            $fatal(1, "config_fifo: PROG_FULL_THRESH (%0d) out of range 1..%0d", PROG_FULL_THRESH, WRITE_DEPTH);
        if (PROG_EMPTY_THRESH < 0 || PROG_EMPTY_THRESH >= READ_DEPTH)
            $fatal(1, "config_fifo: PROG_EMPTY_THRESH (%0d) out of range 0..%0d", PROG_EMPTY_THRESH, READ_DEPTH - 1);
        if (!(MEM_TYPE == "AUTO" || MEM_TYPE == "BRAM" || MEM_TYPE == "LUTRAM"))
            $fatal(1, "config_fifo: MEM_TYPE (%0s) must be AUTO, BRAM, or LUTRAM", MEM_TYPE);
    end
    // synthesis translate_on

    // -------------------------------------------------------------------------
    // Effective read clock & reset synchronization
    // -------------------------------------------------------------------------
    wire rclk_eff = (FIFO_ASYNC != 0) ? rclk : wclk;

    wire wrst_n_int, rrst_n_int;
    wire wr_rst_busy_int, rd_rst_busy_int;

    generate
        if (FIFO_ASYNC != 0) begin : G_RST_ASYNC
            wire async_rst_comb_n = wrst_n & rrst_n;
            if (RESET_SYNC_EN != 0) begin : G_RSYNC
                fifo_rst_sync #(.STAGES(SYNC_STAGES)) u_wrst_sync (
                    .clk         (wclk),
                    .async_rst_n (async_rst_comb_n),
                    .sync_rst_n  (wrst_n_int),
                    .rst_busy    (wr_rst_busy_int)
                );
                fifo_rst_sync #(.STAGES(SYNC_STAGES)) u_rrst_sync (
                    .clk         (rclk_eff),
                    .async_rst_n (async_rst_comb_n),
                    .sync_rst_n  (rrst_n_int),
                    .rst_busy    (rd_rst_busy_int)
                );
            end else begin : G_RNOSYNC
                // External reset bridges must flush both domains together and
                // release synchronously to their respective clocks.
                assign wrst_n_int      = wrst_n;
                assign rrst_n_int      = rrst_n;
                assign wr_rst_busy_int = ~wrst_n;
                assign rd_rst_busy_int = ~rrst_n;
            end
        end else begin : G_RST_SYNC
            if (RESET_SYNC_EN != 0) begin : G_SRSYNC
                fifo_rst_sync #(.STAGES(SYNC_STAGES)) u_srst_sync (
                    .clk         (wclk),
                    .async_rst_n (wrst_n),
                    .sync_rst_n  (wrst_n_int),
                    .rst_busy    (wr_rst_busy_int)
                );
                assign rrst_n_int      = wrst_n_int;
                assign rd_rst_busy_int = wr_rst_busy_int;
            end else begin : G_SRNOSYNC
                assign wrst_n_int      = wrst_n;
                assign rrst_n_int      = wrst_n;
                assign wr_rst_busy_int = ~wrst_n;
                assign rd_rst_busy_int = ~wrst_n;
            end
        end
    endgenerate

    assign wr_rst_busy = wr_rst_busy_int;
    assign rd_rst_busy = rd_rst_busy_int;

    // -------------------------------------------------------------------------
    // Pointer buses & CDC synchronizers
    // -------------------------------------------------------------------------
    wire                  wr_accept;
    wire [ADDR_WIDTH-1:0] waddr;
    wire [WRITE_SUB_W-1:0] wsub;
    wire [ADDR_WIDTH:0]   wptr;
    wire [ADDR_WIDTH:0]   wbin;
    wire [ADDR_WIDTH:0]   wbinnext;
    wire                  full_reg;

    wire                  core_rd_en;
    wire                  core_rd_accept;
    wire [ADDR_WIDTH-1:0] raddr;
    wire [READ_SUB_W-1:0] rsub;
    wire [ADDR_WIDTH:0]   rptr;
    wire [ADDR_WIDTH:0]   rbin;
    wire [ADDR_WIDTH:0]   rbinnext;
    wire                  core_empty_reg;
    wire                  core_almost_empty;
    wire                  core_prog_empty;
    wire                  core_valid_reg;
    wire [RD_CNT_W-1:0]   core_rd_data_count;

    wire [ADDR_WIDTH:0]   wq2_rptr;
    wire [ADDR_WIDTH:0]   rq2_wptr;

    generate
        if (FIFO_ASYNC != 0) begin : G_CDC_SYNC
            fifo_cdc_sync #(.WIDTH(ADDR_WIDTH + 1), .STAGES(SYNC_STAGES)) u_sync_r2w (
                .clk   (wclk),
                .rst_n (wrst_n_int),
                .din   (rptr),
                .dout  (wq2_rptr)
            );
            fifo_cdc_sync #(.WIDTH(ADDR_WIDTH + 1), .STAGES(SYNC_STAGES)) u_sync_w2r (
                .clk   (rclk_eff),
                .rst_n (rrst_n_int),
                .din   (wptr),
                .dout  (rq2_wptr)
            );
        end else begin : G_NO_CDC
            assign wq2_rptr = {(ADDR_WIDTH+1){1'b0}};
            assign rq2_wptr = {(ADDR_WIDTH+1){1'b0}};
        end
    endgenerate

    // -------------------------------------------------------------------------
    // Write & Read pointer controllers
    // -------------------------------------------------------------------------
    fifo_wptr_ctrl #(
        .BRAM_PORT        (USE_BRAM),
        .FIFO_ASYNC       (FIFO_ASYNC),
        .ADDR_WIDTH       (ADDR_WIDTH),
        .WRITE_RATIO      (WRITE_RATIO),
        .SUB_WIDTH        (WRITE_SUB_W),
        .WRITE_DEPTH      (WRITE_DEPTH),
        .HIGH_PERFORMANCE (HIGH_PERFORMANCE),
        .PROG_FULL_THRESH (PROG_FULL_THRESH)
    ) u_wptr_ctrl (
        .wclk           (wclk),
        .wrst_n         (wrst_n_int),
        .wr_rst_busy    (wr_rst_busy_int),
        .wr_en          (wr_en),
        .peer_rgray     (wq2_rptr),
        .peer_rbin_sync (rbinnext),
        .wr_accept      (wr_accept),
        .waddr          (waddr),
        .wsub           (wsub),
        .wptr           (wptr),
        .wbin           (wbin),
        .wbinnext       (wbinnext),
        .full_reg       (full_reg),
        .almost_full    (almost_full),
        .prog_full      (prog_full),
        .wr_ack         (wr_ack),
        .overflow       (overflow),
        .wr_data_count  (wr_data_count)
    );

    assign full = full_reg | wr_rst_busy_int;

    fifo_rptr_ctrl #(
        .BRAM_PORT         (USE_BRAM),
        .FIFO_ASYNC        (FIFO_ASYNC),
        .ADDR_WIDTH        (ADDR_WIDTH),
        .READ_RATIO        (READ_RATIO),
        .SUB_WIDTH         (READ_SUB_W),
        .READ_DEPTH        (READ_DEPTH),
        .HIGH_PERFORMANCE (HIGH_PERFORMANCE),
        .PROG_EMPTY_THRESH (PROG_EMPTY_THRESH)
    ) u_rptr_ctrl (
        .rclk           (rclk_eff),
        .rrst_n         (rrst_n_int),
        .rd_rst_busy    (rd_rst_busy_int),
        .rd_en          (core_rd_en),
        .peer_wgray     (rq2_wptr),
        .peer_wbin_sync (wbinnext),
        .rd_accept      (core_rd_accept),
        .raddr          (raddr),
        .rsub           (rsub),
        .rptr           (rptr),
        .rbin           (rbin),
        .rbinnext       (rbinnext),
        .empty_reg      (core_empty_reg),
        .almost_empty   (core_almost_empty),
        .prog_empty     (core_prog_empty),
        .valid_reg      (core_valid_reg),
        .rd_data_count  (core_rd_data_count)
    );

    // -------------------------------------------------------------------------
    // Synchronous Simple Dual-Port RAM (BRAM or LUT-RAM)
    // -------------------------------------------------------------------------
    wire [READ_WIDTH-1:0] mem_rdata;
    wire [READ_WIDTH-1:0] port_data;
    wire port_we, port_re;
    generate
        if (USE_BRAM != 0) begin : G_BRAM_CTRL
            // A falling-edge sample of the *synchronized* reset release
            // arms the very first legal rising-edge write. This keeps
            // asynchronous-control FFs off the BRAM WE/EN/ADDR inputs.
            // wr_en itself must be a synchronous input from the writer.
            // With an external bridge the integrator supplies this enable
            // directly with synchronous release and reset held over a clock.
            wire armed;
            if (RESET_SYNC_EN != 0) begin : G_ARM
                reg armed_q = 1'b0;
                always @(negedge wclk) armed_q <= wrst_n_int;
                assign armed = armed_q;
            end else begin : G_EXTERNAL
                assign armed = wrst_n_int;
            end
            assign port_we = wr_en && !full_reg && armed;

            // A nonempty queue may reread its own head on a stalled cycle.
            // Only an accepted read may change the visible RAM response.
            // Preserve the previous response even when the head advances
            // and AXIS holds a second beat in the RAM response slot.
            assign port_re = !core_empty_reg;
            reg accepted_q;
            reg [READ_WIDTH-1:0] held_q;
            always @(posedge rclk_eff) begin
                accepted_q <= core_rd_accept;
                if (accepted_q) held_q <= port_data;
            end
            assign mem_rdata = accepted_q ? port_data : held_q;
        end else begin : G_LUTRAM_CTRL
            assign port_we = wr_accept;
            assign port_re = core_rd_accept;
            assign mem_rdata = port_data;
        end
    endgenerate

    fifo_mem #(
        .WRITE_WIDTH    (WRITE_WIDTH),
        .READ_WIDTH     (READ_WIDTH),
        .GROUP_WIDTH    (GROUP_WIDTH),
        .LANE_WIDTH     (LANE_WIDTH),
        .BANK_COUNT     (BANK_COUNT),
        .ADDR_WIDTH     (ADDR_WIDTH),
        .WRITE_SUB_W    (WRITE_SUB_W),
        .READ_SUB_W     (READ_SUB_W),
        .USE_BRAM       (USE_BRAM),
        .FIRST_WORD_MSB (FIRST_WORD_MSB)
    ) u_mem (
        .wclk  (wclk),
        .wr_en (port_we),
        .waddr (waddr),
        .wsub  (wsub),
        .wdata (din),
        .rclk  (rclk_eff),
        .rd_en (port_re),
        .raddr (raddr),
        .rsub  (rsub),
        .rdata (port_data)
    );

    // -------------------------------------------------------------------------
    // Read output stage: Standard (1-cycle latency) vs FWFT (0-cycle latency)
    // -------------------------------------------------------------------------
    reg underflow_reg;

    generate
        if (FWFT_MODE != 0) begin : G_FWFT
            wire [READ_WIDTH-1:0] fwft_dout;
            wire                  fwft_empty;
            wire                  fwft_valid;
            wire [1:0]            fwft_occ;
            wire [RD_CNT_W-1:0]   rd_cnt_eff;

            fifo_fwft_adapter #(.DATA_WIDTH(READ_WIDTH)) u_fwft (
                .rclk        (rclk_eff),
                .rrst_n      (rrst_n_int),
                .rd_rst_busy (rd_rst_busy_int),
                .core_empty  (core_empty_reg),
                .core_dout   (mem_rdata),
                .core_rd_en  (core_rd_en),
                .rd_en       (rd_en),
                .dout        (fwft_dout),
                .empty       (fwft_empty),
                .valid       (fwft_valid),
                .adapter_occ (fwft_occ)
            );

            // Match adapter occupancy to the sample used by u_rptr_ctrl.
            wire [1:0] sampled_occ;
            if (HIGH_PERFORMANCE != 0) begin : G_PIPE_OCC
                reg [1:0] occ_q;
                always @(posedge rclk_eff or negedge rrst_n_int) begin
                    if (!rrst_n_int) occ_q <= 0;
                    else occ_q <= fwft_occ;
                end
                assign sampled_occ = occ_q;
            end else begin : G_INLINE_OCC
                assign sampled_occ = fwft_occ;
            end
            assign rd_cnt_eff    = core_rd_data_count + {{(RD_CNT_W-2){1'b0}}, sampled_occ};
            assign dout          = fwft_dout;
            assign empty         = fwft_empty | rd_rst_busy_int;
            assign valid         = fwft_valid & ~rd_rst_busy_int;
            assign rd_data_count = rd_cnt_eff;
            assign almost_empty  = (rd_cnt_eff <= 1);
            assign prog_empty    = (rd_cnt_eff <= PROG_EMPTY_THRESH);

        end else begin : G_STD
            assign core_rd_en    = rd_en;
            assign dout          = mem_rdata;
            assign empty         = core_empty_reg | rd_rst_busy_int;
            assign valid         = core_valid_reg;
            assign rd_data_count = core_rd_data_count;
            assign almost_empty  = core_almost_empty;
            assign prog_empty    = core_prog_empty;

        end
    endgenerate

    // Both modes use the externally visible empty indication, including reset busy.
    always @(posedge rclk_eff or negedge rrst_n_int) begin
        if (!rrst_n_int) underflow_reg <= 1'b0;
        else underflow_reg <= rd_en && empty;
    end
    assign underflow = underflow_reg;

endmodule
