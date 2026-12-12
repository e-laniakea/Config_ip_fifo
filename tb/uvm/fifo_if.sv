`timescale 1ns/1ps
// =============================================================================
// Interface : fifo_if
// Purpose   : Dual-clock verification interface for config_fifo with dynamic
//             clock-period control and built-in synchronous protocol assertions.
// =============================================================================
interface fifo_if;
    localparam int MAX_W   = 256;
    localparam int MAX_CNT = 16;

    // Configurable clock timing (set in UVM build_phase before run_phase)
    real wclk_period_ns = 10.0;
    real rclk_period_ns = 10.0;
    real rclk_phase_ns  = 0.0;
    bit clocks_configured = 1'b0;

    // Clocks & resets
    bit   wclk = 1'b0;
    bit   rclk = 1'b0;
    logic wrst_n = 1'b0;
    logic rrst_n = 1'b0;

    // Write domain
    logic               wr_en = 1'b0;
    logic [MAX_W-1:0]   din   = '0;
    logic               full;
    logic               almost_full;
    logic               prog_full;
    logic               wr_ack;
    logic               overflow;
    logic               wr_rst_busy;
    logic [MAX_CNT-1:0] wr_data_count;

    // Read domain
    logic               rd_en = 1'b0;
    logic [MAX_W-1:0]   dout;
    logic               valid;
    logic               empty;
    logic               almost_empty;
    logic               prog_empty;
    logic               underflow;
    logic               rd_rst_busy;
    logic [MAX_CNT-1:0] rd_data_count;

    // Configuration flags for assertions
    bit assertions_en = 1'b1;
    bit fwft_mode     = 1'b0;
    int read_width    = 32;
    int write_depth, prog_full_thresh, prog_empty_thresh;

    // Write-domain protocol assertions
    bit prev_wr_accept = 1'b0;
    bit prev_overflow  = 1'b0;
    always @(posedge wclk) begin
        if (!wrst_n || wr_rst_busy) begin
            prev_wr_accept <= 1'b0;
            prev_overflow  <= 1'b0;
        end else if (assertions_en) begin
            if ($isunknown({wr_rst_busy, wr_en, full, almost_full, prog_full, wr_ack, overflow, wr_data_count}))
                uvm_pkg::uvm_report_error("FIFO_ASSERT_W", "X/Z on write-domain controls or status");
            if (wr_en && !full && $isunknown(din))
                uvm_pkg::uvm_report_error("FIFO_ASSERT_W", "Accepted write has X/Z data");
            if (wr_ack !== prev_wr_accept)
                uvm_pkg::uvm_report_error("FIFO_ASSERT_W", "wr_ack mismatch against previous write acceptance");
            if (overflow !== prev_overflow)
                uvm_pkg::uvm_report_error("FIFO_ASSERT_W", "overflow mismatch against previous rejected write");
            if (almost_full !== (wr_data_count >= write_depth - 1) || prog_full !== (wr_data_count >= prog_full_thresh))
                uvm_pkg::uvm_report_error("FIFO_ASSERT_W", "Write flags disagree with write-domain count");
            prev_wr_accept <= (wr_en && !full && !wr_rst_busy);
            prev_overflow  <= (wr_en && full);
        end
    end

    // Read-domain protocol assertions
    bit               prev_fwft_hold = 1'b0;
    bit               prev_rd_accept = 1'b0;
    bit               prev_underflow = 1'b0;
    logic [MAX_W-1:0] prev_fwft_dout = '0;
    always @(posedge rclk) begin
        if (!rrst_n || rd_rst_busy) begin
            prev_fwft_hold <= 1'b0;
            prev_rd_accept <= 1'b0;
            prev_underflow <= 1'b0;
            prev_fwft_dout <= '0;
        end else if (assertions_en) begin
            if ($isunknown({rd_rst_busy, rd_en, empty, almost_empty, prog_empty, valid, underflow, rd_data_count}))
                uvm_pkg::uvm_report_error("FIFO_ASSERT_R", "X/Z on read-domain controls or status");
            if (!fwft_mode && valid !== prev_rd_accept)
                uvm_pkg::uvm_report_error("FIFO_ASSERT_R", "Standard valid mismatch against previous read acceptance");
            if (underflow !== prev_underflow)
                uvm_pkg::uvm_report_error("FIFO_ASSERT_R", "underflow mismatch against previous rejected read");
            if (almost_empty !== (rd_data_count <= 1) || prog_empty !== (rd_data_count <= prog_empty_thresh))
                uvm_pkg::uvm_report_error("FIFO_ASSERT_R", "Read flags disagree with read-domain count");
            prev_rd_accept <= (rd_en && !empty);
            prev_underflow <= (rd_en && empty);
            if (valid === 1'b1) begin
                for (int b = 0; b < read_width; b++) begin
                    if ($isunknown(dout[b])) begin
                        uvm_pkg::uvm_report_error("FIFO_ASSERT_R", $sformatf("dout[%0d] is X/Z while valid=1", b));
                        break;
                    end
                end
            end
            if (fwft_mode) begin
                if (valid !== !empty)
                    uvm_pkg::uvm_report_error("FIFO_ASSERT_R", "FWFT valid and empty mismatch");
                if (prev_fwft_hold) begin
                    if (valid !== 1'b1)
                        uvm_pkg::uvm_report_error("FIFO_ASSERT_R", "FWFT valid dropped without rd_en");
                    if (dout !== prev_fwft_dout)
                        uvm_pkg::uvm_report_error("FIFO_ASSERT_R", "FWFT dout changed without rd_en");
                end
                prev_fwft_hold <= (valid && !rd_en);
                prev_fwft_dout <= dout;
            end
        end
    end
endinterface
