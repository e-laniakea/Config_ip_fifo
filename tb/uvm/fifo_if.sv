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

    // Write-domain protocol assertions
    bit prev_wr_accept = 1'b0;
    always @(posedge wclk) begin
        if (!wrst_n || wr_rst_busy) begin
            prev_wr_accept <= 1'b0;
        end else if (assertions_en) begin
            if ($isunknown({full, almost_full, prog_full, wr_ack, overflow, wr_data_count}))
                $error("%0t [FIFO_ASSERT_W] X/Z detected on write-domain status outputs", $time);
            if (wr_ack !== prev_wr_accept)
                $error("%0t [FIFO_ASSERT_W] wr_ack=%b mismatch expected prev_wr_accept=%b", $time, wr_ack, prev_wr_accept);
            prev_wr_accept <= (wr_en && !full && !wr_rst_busy);
        end
    end

    // Read-domain protocol assertions
    bit               prev_fwft_hold = 1'b0;
    logic [MAX_W-1:0] prev_fwft_dout = '0;
    always @(posedge rclk) begin
        if (!rrst_n || rd_rst_busy) begin
            prev_fwft_hold <= 1'b0;
            prev_fwft_dout <= '0;
        end else if (assertions_en) begin
            if ($isunknown({empty, almost_empty, prog_empty, valid, underflow, rd_data_count}))
                $error("%0t [FIFO_ASSERT_R] X/Z detected on read-domain status outputs", $time);
            if (valid === 1'b1) begin
                for (int b = 0; b < read_width; b++) begin
                    if ($isunknown(dout[b])) begin
                        $error("%0t [FIFO_ASSERT_R] dout[%0d] is X/Z while valid=1", $time, b);
                        break;
                    end
                end
            end
            if (fwft_mode) begin
                if (valid !== !empty)
                    $error("%0t [FIFO_ASSERT_R] FWFT invariant violated: valid=%b empty=%b", $time, valid, empty);
                if (prev_fwft_hold) begin
                    if (valid !== 1'b1)
                        $error("%0t [FIFO_ASSERT_R] FWFT valid dropped without rd_en", $time);
                    if (dout !== prev_fwft_dout)
                        $error("%0t [FIFO_ASSERT_R] FWFT dout changed without rd_en", $time);
                end
                prev_fwft_hold <= (valid && !rd_en);
                prev_fwft_dout <= dout;
            end
        end
    end
endinterface
