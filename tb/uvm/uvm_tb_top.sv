`timescale 1ns/1ps
// =============================================================================
// Module : uvm_tb_top
// Purpose: Parameterized UVM 1.2 top-level harness for config_fifo.
// =============================================================================
module uvm_tb_top #(
    parameter int FIFO_ASYNC        = 1,
    parameter int WRITE_WIDTH       = 32,
    parameter int READ_WIDTH        = 32,
    parameter int WRITE_DEPTH       = 64,
    parameter int FWFT_MODE         = 1,
    parameter int SYNC_STAGES       = 2,
    parameter int PROG_FULL_THRESH  = 48,
    parameter int PROG_EMPTY_THRESH = 8,
    parameter int FIRST_WORD_MSB    = 1,
    parameter int USE_LUTRAM        = 0,
    parameter int USE_BRAM          = 0,
    parameter int HIGH_PERFORMANCE  = 0
);
    import uvm_pkg::*;
    import fifo_uvm_pkg::*;

    localparam int READ_DEPTH = (WRITE_WIDTH * WRITE_DEPTH) / READ_WIDTH;
    localparam int WR_CNT_W   = $clog2(WRITE_DEPTH + 1);
    localparam int RD_CNT_W   = $clog2(READ_DEPTH  + 1);
    // Use packed ASCII for the Verilog-2001 parameter. A SystemVerilog string
    // can silently miss the block RAM comparison on older simulators.
    localparam [47:0] MEM_STR = USE_BRAM ? "BRAM" : USE_LUTRAM ? "LUTRAM" : "AUTO";

    fifo_if vif();

    // Keep the timeout local to this module's time unit, independent of the
    // simulator's precompiled UVM package time unit.
    initial begin
        #1ms;
        uvm_report_fatal("TIMEOUT", "FIFO test did not complete in 1 ms");
    end

    // Start both clocks only after UVM has selected the periods and phase.
    initial begin
        wait (vif.clocks_configured);
        forever #(vif.wclk_period_ns / 2.0) vif.wclk = ~vif.wclk;
    end

    initial begin
        wait (vif.clocks_configured);
        if (FIFO_ASYNC == 0) begin
            forever @(vif.wclk) vif.rclk = vif.wclk;
        end else begin
            if (vif.rclk_phase_ns > 0.0) #(vif.rclk_phase_ns);
            forever #(vif.rclk_period_ns / 2.0) vif.rclk = ~vif.rclk;
        end
    end

    wire [WRITE_WIDTH-1:0] dut_din = vif.din[WRITE_WIDTH-1:0];
    wire [READ_WIDTH-1:0]  dut_dout;
    wire [WR_CNT_W-1:0]    dut_wr_cnt;
    wire [RD_CNT_W-1:0]    dut_rd_cnt;

    assign vif.dout          = {{(256 - READ_WIDTH){1'b0}}, dut_dout};
    assign vif.wr_data_count = {{(16  - WR_CNT_W){1'b0}},   dut_wr_cnt};
    assign vif.rd_data_count = {{(16  - RD_CNT_W){1'b0}},   dut_rd_cnt};

    config_fifo #(
        .FIFO_ASYNC        (FIFO_ASYNC),
        .WRITE_WIDTH       (WRITE_WIDTH),
        .READ_WIDTH        (READ_WIDTH),
        .WRITE_DEPTH       (WRITE_DEPTH),
        .FWFT_MODE         (FWFT_MODE),
        .SYNC_STAGES       (SYNC_STAGES),
        .PROG_FULL_THRESH  (PROG_FULL_THRESH),
        .PROG_EMPTY_THRESH (PROG_EMPTY_THRESH),
        .MEM_TYPE          (MEM_STR),
        .HIGH_PERFORMANCE  (HIGH_PERFORMANCE),
        .FIRST_WORD_MSB    (FIRST_WORD_MSB),
        .RESET_SYNC_EN     (1)
    ) dut (
        .wclk          (vif.wclk),
        .wrst_n        (vif.wrst_n),
        .wr_en         (vif.wr_en),
        .din           (dut_din),
        .full          (vif.full),
        .almost_full   (vif.almost_full),
        .prog_full     (vif.prog_full),
        .wr_ack        (vif.wr_ack),
        .overflow      (vif.overflow),
        .wr_rst_busy   (vif.wr_rst_busy),
        .wr_data_count (dut_wr_cnt),
        .rclk          (vif.rclk),
        .rrst_n        (vif.rrst_n),
        .rd_en         (vif.rd_en),
        .dout          (dut_dout),
        .valid         (vif.valid),
        .empty         (vif.empty),
        .almost_empty  (vif.almost_empty),
        .prog_empty    (vif.prog_empty),
        .underflow     (vif.underflow),
        .rd_rst_busy   (vif.rd_rst_busy),
        .rd_data_count (dut_rd_cnt)
    );

    initial begin
        if (USE_BRAM && USE_LUTRAM) $fatal(1, "Conflicting memory selections");
        if (WRITE_WIDTH > 256 || READ_WIDTH > 256 || WR_CNT_W > 16 || RD_CNT_W > 16)
            $fatal(1, "UVM interface width exceeded");
        $display("FIFO_CFG MEM_TYPE=%0s USE_BRAM=%0d HIGH_PERFORMANCE=%0d", MEM_STR, dut.USE_BRAM, HIGH_PERFORMANCE);
        if ((USE_BRAM && !dut.USE_BRAM) || (USE_LUTRAM && dut.USE_BRAM))
            $fatal(1, "Memory request does not match DUT selection");
        uvm_config_db#(virtual fifo_if)::set(null, "*", "vif", vif);
        uvm_config_db#(int)::set(null, "*", "FIFO_ASYNC",        FIFO_ASYNC);
        uvm_config_db#(int)::set(null, "*", "WRITE_WIDTH",       WRITE_WIDTH);
        uvm_config_db#(int)::set(null, "*", "READ_WIDTH",        READ_WIDTH);
        uvm_config_db#(int)::set(null, "*", "WRITE_DEPTH",       WRITE_DEPTH);
        uvm_config_db#(int)::set(null, "*", "READ_DEPTH",        READ_DEPTH);
        uvm_config_db#(int)::set(null, "*", "FWFT_MODE",         FWFT_MODE);
        uvm_config_db#(int)::set(null, "*", "PROG_FULL_THRESH",  PROG_FULL_THRESH);
        uvm_config_db#(int)::set(null, "*", "PROG_EMPTY_THRESH", PROG_EMPTY_THRESH);
        uvm_config_db#(int)::set(null, "*", "FIRST_WORD_MSB",    FIRST_WORD_MSB);
        run_test();
    end
endmodule
