`timescale 1ns/1ps
// =============================================================================
// Module : sweep_tb
// Purpose: Exhaustive multi-parameter regression testbench for config_fifo
//          covering Async/Sync, Standard/FWFT, BRAM/LUTRAM, all width ratios
//          (1:1, 1:2, 1:4, 1:8, 2:1, 4:1, 8:1), MSB/LSB packing, and SYNC_STAGES.
// =============================================================================
module sweep_tb #(
    parameter int FIFO_ASYNC     = 1,
    parameter int WRITE_WIDTH    = 32,
    parameter int READ_WIDTH     = 32,
    parameter int WRITE_DEPTH    = 32,
    parameter int FWFT_MODE      = 1,
    parameter int SYNC_STAGES    = 2,
    parameter int USE_BRAM       = 1,
    parameter int FIRST_WORD_MSB = 1
);
    localparam int READ_DEPTH = (WRITE_WIDTH * WRITE_DEPTH) / READ_WIDTH;
    localparam int WR_CNT_W   = $clog2(WRITE_DEPTH + 1);
    localparam int RD_CNT_W   = $clog2(READ_DEPTH  + 1);
    localparam int LANE_W     = (WRITE_WIDTH <= READ_WIDTH) ? WRITE_WIDTH : READ_WIDTH;
    localparam int WR_LANES   = WRITE_WIDTH / LANE_W;
    localparam int RD_LANES   = READ_WIDTH  / LANE_W;
    // Match the Verilog parameter with packed ASCII in mixed-language runs.
    localparam [47:0] MEM_STR = (USE_BRAM != 0) ? "BRAM" : "LUTRAM";
    initial begin
        if (dut.USE_BRAM !== (USE_BRAM != 0))
            $fatal(1, "Sweep memory selection does not match the DUT");
    end

    bit wclk = 0, rclk = 0;
    always #5.0 wclk = ~wclk;
    initial begin
        if (FIFO_ASYNC == 0) begin
            forever @(wclk) rclk = wclk;
        end else begin
            #2.3;
            forever #6.7 rclk = ~rclk;
        end
    end

    reg                    wrst_n = 0, rrst_n = 0;
    reg                    wr_en = 0, rd_en = 0;
    reg  [WRITE_WIDTH-1:0] din = 0;
    wire [READ_WIDTH-1:0]  dout;
    wire                   full, almost_full, prog_full, wr_ack, overflow, wr_rst_busy;
    wire                   valid, empty, almost_empty, prog_empty, underflow, rd_rst_busy;
    wire [WR_CNT_W-1:0]    wr_data_count;
    wire [RD_CNT_W-1:0]    rd_data_count;

    config_fifo #(
        .FIFO_ASYNC        (FIFO_ASYNC),
        .WRITE_WIDTH       (WRITE_WIDTH),
        .READ_WIDTH        (READ_WIDTH),
        .WRITE_DEPTH       (WRITE_DEPTH),
        .FWFT_MODE         (FWFT_MODE),
        .SYNC_STAGES       (SYNC_STAGES),
        .PROG_FULL_THRESH  (WRITE_DEPTH * 3 / 4),
        .PROG_EMPTY_THRESH (READ_DEPTH / 4),
        .MEM_TYPE          (MEM_STR),
        .FIRST_WORD_MSB    (FIRST_WORD_MSB),
        .RESET_SYNC_EN     (1)
    ) dut (
        .wclk          (wclk),
        .wrst_n        (wrst_n),
        .wr_en         (wr_en),
        .din           (din),
        .full          (full),
        .almost_full   (almost_full),
        .prog_full     (prog_full),
        .wr_ack        (wr_ack),
        .overflow      (overflow),
        .wr_rst_busy   (wr_rst_busy),
        .wr_data_count (wr_data_count),
        .rclk          (rclk),
        .rrst_n        (rrst_n),
        .rd_en         (rd_en),
        .dout          (dout),
        .valid         (valid),
        .empty         (empty),
        .almost_empty  (almost_empty),
        .prog_empty    (prog_empty),
        .underflow     (underflow),
        .rd_rst_busy   (rd_rst_busy),
        .rd_data_count (rd_data_count)
    );

    logic [LANE_W-1:0] exp_q[$];
    int total_wr = 0, total_rd = 0;
    localparam int NUM_WR = WRITE_DEPTH * 3;
    localparam int NUM_RD = READ_DEPTH  * 3;

    // Monitor accepted writes
    always @(posedge wclk) begin
        if (wrst_n && !wr_rst_busy) begin
            if (overflow) $fatal(1, "Unexpected overflow!");
            if (wr_en && !full) begin
                for (int l = 0; l < WR_LANES; l++) begin
                    if (FIRST_WORD_MSB != 0)
                        exp_q.push_back(din[WRITE_WIDTH - 1 - l*LANE_W -: LANE_W]);
                    else
                        exp_q.push_back(din[l*LANE_W +: LANE_W]);
                end
                total_wr++;
            end
        end
    end

    // Monitor accepted reads
    always @(posedge rclk) begin
        if (rrst_n && !rd_rst_busy) begin
            if (underflow) $fatal(1, "Unexpected underflow!");
            if ((FWFT_MODE != 0 && rd_en && !empty) || (FWFT_MODE == 0 && valid)) begin
                automatic logic [READ_WIDTH-1:0] exp_w = '0;
                if (exp_q.size() < RD_LANES) $fatal(1, "Scoreboard underflow!");
                for (int l = 0; l < RD_LANES; l++) begin
                    automatic logic [LANE_W-1:0] lv = exp_q.pop_front();
                    if (FIRST_WORD_MSB != 0)
                        exp_w[READ_WIDTH - 1 - l*LANE_W -: LANE_W] = lv;
                    else
                        exp_w[l*LANE_W +: LANE_W] = lv;
                end
                if (dout !== exp_w)
                    $fatal(1, "Mismatch at rd=%0d got=0x%h exp=0x%h", total_rd, dout, exp_w);
                total_rd++;
            end
        end
    end

    initial begin
        repeat (5) @(posedge wclk);
        repeat (5) @(posedge rclk);
        @(negedge wclk);
        wrst_n = 1; rrst_n = 1;
        wait (!wr_rst_busy && !rd_rst_busy);
        repeat (2) @(posedge wclk);

        fork
            // Writer thread: burst + random pauses
            begin
                for (int i = 0; i < NUM_WR; i++) begin
                    automatic logic [WRITE_WIDTH-1:0] pat;
                    for (int k = 0; k < WRITE_WIDTH; k++) pat[k] = ((i * 73 + k * 19 + 7) >> (k % 5)) & 1'b1;
                    @(negedge wclk);
                    while (full || wr_rst_busy) begin
                        wr_en = 0;
                        @(negedge wclk);
                    end
                    din   = pat;
                    wr_en = 1;
                    @(posedge wclk);
                    if ((i % 17) == 5) begin
                        @(negedge wclk); wr_en = 0; @(posedge wclk);
                    end
                end
                @(negedge wclk); wr_en = 0;
            end

            // Reader thread: burst + random backpressure
            begin
                for (int j = 0; j < NUM_RD; j++) begin
                    @(negedge rclk);
                    while (empty || rd_rst_busy) begin
                        rd_en = 0;
                        @(negedge rclk);
                    end
                    rd_en = 1;
                    @(posedge rclk);
                    if ((j % 13) == 3) begin
                        @(negedge rclk); rd_en = 0; repeat (2) @(posedge rclk);
                    end
                end
                @(negedge rclk); rd_en = 0;
            end
        join

        repeat (12) @(posedge rclk);
        if (total_wr != NUM_WR || total_rd != NUM_RD || exp_q.size() != 0 || !empty)
            $fatal(1, "Incomplete: wr=%0d/%0d rd=%0d/%0d q=%0d empty=%b", total_wr, NUM_WR, total_rd, NUM_RD, exp_q.size(), empty);

        $display("PASS async=%0d W=%0d->%0d D=%0d fwft=%0d sync=%0d mem=%s msb=%0d words=%0d->%0d",
                 FIFO_ASYNC, WRITE_WIDTH, READ_WIDTH, WRITE_DEPTH, FWFT_MODE, SYNC_STAGES, MEM_STR, FIRST_WORD_MSB, total_wr, total_rd);
        $finish;
    end
endmodule
