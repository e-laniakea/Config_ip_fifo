`timescale 1ns/1ps
// =============================================================================
// Module : xfifo_case_driver
// Purpose: Reusable driver + bit-exact golden scoreboard + latency/occupancy
//          probe matching fifo_uvm_pkg.sv to benchmark Xilinx fifo_generator
//          v13.2 on all fifodepthcalculationmadeeasy2.pdf workloads.
// =============================================================================
module xfifo_case_driver #(
    parameter string CASE_NAME       = "Case",
    parameter int    PDF_MIN_DEPTH   = 45,
    parameter int    FIFO_DEPTH      = 64,
    parameter real   WCLK_PERIOD_NS  = 12.5,
    parameter real   RCLK_PERIOD_NS  = 20.0,
    parameter real   RCLK_PHASE_NS   = 3.0,
    parameter int    BURST_LEN       = 120,
    parameter int    WR_IDLE         = 0,
    parameter int    RD_IDLE         = 0,
    parameter int    RD_INIT_IDLE    = 0,
    parameter bit    USE_CASE9_RD    = 1'b0
) (
    output bit         wclk,
    output bit         rclk,
    output logic       rst,
    output logic       wr_en,
    output logic [31:0] din,
    input  wire        full,
    input  wire        overflow,
    input  wire        wr_rst_busy,
    output logic       rd_en,
    input  wire [31:0] dout,
    input  wire        empty,
    input  wire        valid,
    input  wire        underflow,
    input  wire        rd_rst_busy,

    output bit         done,
    output int         err_cnt,
    output int         peak_live_occ,
    output int         full_stalls,
    output real        first_lat_ns,
    output real        burst_dur_ns,
    output int         wr_words,
    output int         rd_words
);
    logic [31:0] exp_q[$];
    realtime     first_wr_ns = -1.0;
    realtime     first_rd_ns = -1.0;
    realtime     last_rd_ns  = 0.0;

    initial begin
        wclk = 1'b0;
        forever #(WCLK_PERIOD_NS / 2.0) wclk = ~wclk;
    end

    initial begin
        rclk = 1'b0;
        if (RCLK_PHASE_NS > 0.0) #(RCLK_PHASE_NS);
        forever #(RCLK_PERIOD_NS / 2.0) rclk = ~rclk;
    end

    // Write monitor
    always @(posedge wclk) begin
        if (!rst && !wr_rst_busy) begin
            if (overflow) begin
                $display("ERROR [%s] Unexpected overflow at %0t", CASE_NAME, $time);
                err_cnt++;
            end
            if (wr_en && !full) begin
                if (first_wr_ns < 0.0) first_wr_ns = $realtime;
                exp_q.push_back(din);
                wr_words++;
                if (exp_q.size() > peak_live_occ) peak_live_occ = exp_q.size();
            end
        end
    end

    // Read monitor (FWFT semantics: valid data consumed when rd_en && !empty)
    always @(posedge rclk) begin
        if (!rst && !rd_rst_busy) begin
            if (underflow) begin
                $display("ERROR [%s] Unexpected underflow at %0t", CASE_NAME, $time);
                err_cnt++;
            end
            if (rd_en && !empty) begin
                logic [31:0] exp_w;
                if (first_rd_ns < 0.0) first_rd_ns = $realtime;
                last_rd_ns = $realtime;
                if (exp_q.size() == 0) begin
                    $display("ERROR [%s] Scoreboard underflow at %0t", CASE_NAME, $time);
                    err_cnt++;
                end else begin
                    exp_w = exp_q.pop_front();
                    if (dout !== exp_w) begin
                        $display("ERROR [%s] Data mismatch at word %0d: got 0x%08h exp 0x%08h",
                                 CASE_NAME, rd_words, dout, exp_w);
                        err_cnt++;
                    end
                end
                rd_words++;
            end
        end
    end

    initial begin
        done          = 1'b0;
        err_cnt       = 0;
        peak_live_occ = 0;
        full_stalls   = 0;
        first_lat_ns  = 0.0;
        burst_dur_ns  = 0.0;
        wr_words      = 0;
        rd_words      = 0;

        rst   = 1'b1;
        wr_en = 1'b0;
        din   = 32'd0;
        rd_en = 1'b0;

        // Reset sequence (matches do_reset(6) + Xilinx safety circuit)
        repeat (6) @(posedge wclk);
        repeat (6) @(posedge rclk);
        @(negedge wclk);
        rst = 1'b0;

        // Wait for Xilinx safety circuit reset completion
        repeat (2) @(posedge wclk);
        wait (wr_rst_busy === 1'b0 && rd_rst_busy === 1'b0);
        repeat (4) @(posedge wclk);
        repeat (4) @(posedge rclk);

        fork
            // Write sequence
            begin
                for (int i = 0; i < BURST_LEN; i++) begin
                    int pre_idle = (i == 0) ? 0 : WR_IDLE;
                    if (pre_idle > 0) begin
                        @(negedge wclk);
                        wr_en <= 1'b0;
                        repeat (pre_idle) @(posedge wclk);
                    end
                    @(negedge wclk);
                    while (full || wr_rst_busy) begin
                        wr_en <= 1'b0;
                        @(posedge wclk);
                        if (full && !wr_rst_busy) full_stalls++;
                        @(negedge wclk);
                    end
                    din   <= 32'h1234_0000 | i[31:0];
                    wr_en <= 1'b1;
                    @(posedge wclk);
                end
                @(negedge wclk);
                wr_en <= 1'b0;
            end

            // Read sequence
            begin
                for (int i = 0; i < BURST_LEN; i++) begin
                    int pre_idle;
                    if (USE_CASE9_RD)
                        pre_idle = ((i % 8) == 0) ? 2 : 0;
                    else
                        pre_idle = (i == 0) ? RD_INIT_IDLE : RD_IDLE;

                    if (pre_idle > 0) begin
                        @(negedge rclk);
                        rd_en <= 1'b0;
                        repeat (pre_idle) @(posedge rclk);
                    end
                    @(negedge rclk);
                    while (empty || rd_rst_busy) begin
                        rd_en <= 1'b0;
                        @(posedge rclk);
                        @(negedge rclk);
                    end
                    rd_en <= 1'b1;
                    @(posedge rclk);
                end
                @(negedge rclk);
                rd_en <= 1'b0;
            end
        join

        repeat (12) @(posedge rclk);

        if (exp_q.size() != 0) begin
            $display("ERROR [%s] %0d unread words left in queue", CASE_NAME, exp_q.size());
            err_cnt++;
        end
        if (wr_words != BURST_LEN || rd_words != BURST_LEN) begin
            $display("ERROR [%s] Word count mismatch wr=%0d rd=%0d exp=%0d", CASE_NAME, wr_words, rd_words, BURST_LEN);
            err_cnt++;
        end
        if (full_stalls != 0) begin
            $display("WARN  [%s] Full stalls observed: %0d cycles (depth=%0d)", CASE_NAME, full_stalls, FIFO_DEPTH);
        end

        first_lat_ns = (first_rd_ns >= 0.0 && first_wr_ns >= 0.0) ? (first_rd_ns - first_wr_ns) : 0.0;
        burst_dur_ns = (last_rd_ns >= first_wr_ns && first_wr_ns >= 0.0) ? (last_rd_ns - first_wr_ns) : 0.0;

        $display("XFIFO_SUMMARY Case=%s | WR=%0d RD=%0d | PDF_Min=%0d | PeakLiveOcc=%0d (Depth=%0d) | Stalls=%0d | FirstLat=%0.2f ns | BurstDur=%0.2f ns | Err=%0d",
                 CASE_NAME, wr_words, rd_words, PDF_MIN_DEPTH, peak_live_occ, FIFO_DEPTH,
                 full_stalls, first_lat_ns, burst_dur_ns, err_cnt);
        done = 1'b1;
    end
endmodule

// =============================================================================
// Top-level benchmark instantiating all 8 PDF depth cases on Xilinx FIFO IP
// =============================================================================
module xfifo_tb;
    localparam int N = 8;

    bit   done          [N];
    int   err_cnt       [N];
    int   peak_live_occ [N];
    int   full_stalls   [N];
    real  first_lat_ns  [N];
    real  burst_dur_ns  [N];
    int   wr_words      [N];
    int   rd_words      [N];

    // Macro to bind a case driver to a specific Xilinx fifo_generator IP depth
    `define INST_XFIFO_CASE(IDX, IP_MOD, CNAME, PMIN, DEPTH, WP, RP, RPH, BLEN, WIDLE, RIDLE, RINIT, C9) \
        wire        wclk_``IDX``, rclk_``IDX``, rst_``IDX``; \
        wire        wr_en_``IDX``, rd_en_``IDX``; \
        wire [31:0] din_``IDX``, dout_``IDX``; \
        wire        full_``IDX``, ovf_``IDX``, wr_rb_``IDX``; \
        wire        empty_``IDX``, vld_``IDX``, udf_``IDX``, rd_rb_``IDX``; \
        xfifo_case_driver #( \
            .CASE_NAME      (CNAME), \
            .PDF_MIN_DEPTH  (PMIN), \
            .FIFO_DEPTH     (DEPTH), \
            .WCLK_PERIOD_NS (WP), \
            .RCLK_PERIOD_NS (RP), \
            .RCLK_PHASE_NS  (RPH), \
            .BURST_LEN      (BLEN), \
            .WR_IDLE        (WIDLE), \
            .RD_IDLE        (RIDLE), \
            .RD_INIT_IDLE   (RINIT), \
            .USE_CASE9_RD   (C9) \
        ) u_drv_``IDX`` ( \
            .wclk          (wclk_``IDX``), \
            .rclk          (rclk_``IDX``), \
            .rst           (rst_``IDX``), \
            .wr_en         (wr_en_``IDX``), \
            .din           (din_``IDX``), \
            .full          (full_``IDX``), \
            .overflow      (ovf_``IDX``), \
            .wr_rst_busy   (wr_rb_``IDX``), \
            .rd_en         (rd_en_``IDX``), \
            .dout          (dout_``IDX``), \
            .empty         (empty_``IDX``), \
            .valid         (vld_``IDX``), \
            .underflow     (udf_``IDX``), \
            .rd_rst_busy   (rd_rb_``IDX``), \
            .done          (done[IDX]), \
            .err_cnt       (err_cnt[IDX]), \
            .peak_live_occ (peak_live_occ[IDX]), \
            .full_stalls   (full_stalls[IDX]), \
            .first_lat_ns  (first_lat_ns[IDX]), \
            .burst_dur_ns  (burst_dur_ns[IDX]), \
            .wr_words      (wr_words[IDX]), \
            .rd_words      (rd_words[IDX]) \
        ); \
        IP_MOD u_dut_``IDX`` ( \
            .rst           (rst_``IDX``), \
            .wr_clk        (wclk_``IDX``), \
            .rd_clk        (rclk_``IDX``), \
            .din           (din_``IDX``), \
            .wr_en         (wr_en_``IDX``), \
            .rd_en         (rd_en_``IDX``), \
            .dout          (dout_``IDX``), \
            .full          (full_``IDX``), \
            .overflow      (ovf_``IDX``), \
            .empty         (empty_``IDX``), \
            .valid         (vld_``IDX``), \
            .underflow     (udf_``IDX``), \
            .rd_data_count (), \
            .wr_data_count (), \
            .wr_rst_busy   (wr_rb_``IDX``), \
            .rd_rst_busy   (rd_rb_``IDX``) \
        );

    `INST_XFIFO_CASE(0, xfifo_d64,  "Case1_80to50MHz_NoIdle",       45,  64, 12.5,   20.0,   3.0,  120, 0, 0,   0, 1'b0)
    `INST_XFIFO_CASE(1, xfifo_d128, "Case3_80to50MHz_Duty50_25",    83, 128, 12.5,   20.0,   4.0,  120, 1, 3,   0, 1'b0)
    `INST_XFIFO_CASE(2, xfifo_d16,  "Case5_30to50MHz_NoIdle",        1,  16, 33.333, 20.0,   5.0,  120, 0, 0,   0, 1'b0)
    `INST_XFIFO_CASE(3, xfifo_d32,  "Case6_30to50MHz_Idle1_3",      20,  32, 33.333, 20.0,   2.5,  120, 1, 3,   0, 1'b0)
    `INST_XFIFO_CASE(4, xfifo_d16,  "Case7_30to30MHz_PhaseShift",    1,  16, 33.333, 33.333, 11.7, 120, 0, 0,   0, 1'b0)
    `INST_XFIFO_CASE(5, xfifo_d64,  "Case8_50to50MHz_Idle1_3",      60,  64, 20.0,   20.0,   6.3,  120, 1, 3,   0, 1'b0)
    `INST_XFIFO_CASE(6, xfifo_d64,  "Case9_100MHz_Burst160_8of10",  32,  64, 10.0,   10.0,   3.7,  160, 0, 0,   0, 1'b1)
    `INST_XFIFO_CASE(7, xfifo_d128, "Case10_25to100MHz_25pctWin",   75, 128, 40.0,   10.0,   2.1,  100, 0, 0, 300, 1'b0)

    string case_names[N] = '{
        "Case1_80to50MHz_NoIdle",
        "Case3_80to50MHz_Duty50_25",
        "Case5_30to50MHz_NoIdle",
        "Case6_30to50MHz_Idle1_3",
        "Case7_30to30MHz_PhaseShift",
        "Case8_50to50MHz_Idle1_3",
        "Case9_100MHz_Burst160_8of10",
        "Case10_25to100MHz_25pctWin"
    };
    int pdf_mins[N] = '{45, 83, 1, 20, 1, 60, 32, 75};
    int depths[N]   = '{64, 128, 16, 32, 16, 64, 64, 128};

    initial begin
        string csv_path = "xfifo_depth_metrics.csv";
        int total_err = 0;
        int fd;

        void'($value$plusargs("METRICS_FILE=%s", csv_path));

        wait (done[0] && done[1] && done[2] && done[3] && done[4] && done[5] && done[6] && done[7]);

        for (int i = 0; i < N; i++) begin
            if (err_cnt[i] !== 0 || wr_words[i] !== rd_words[i] || !wr_words[i])
                $fatal(1, "XILINX FIFO BENCHMARK FAILED case=%0d errors=%0d", i, err_cnt[i]);
        end
        fd = $fopen(csv_path, "w");
        if (fd) begin
            $fdisplay(fd, "case_name,core,pdf_min_depth,fifo_depth,peak_live_occ,first_lat_ns,burst_dur_ns,wr_words,rd_words");
            for (int i = 0; i < N; i++) begin
                total_err += err_cnt[i];
                $fdisplay(fd, "%s,Xilinx_FIFO_Gen,%0d,%0d,%0d,%0.3f,%0.3f,%0d,%0d",
                          case_names[i], pdf_mins[i], depths[i], peak_live_occ[i],
                          first_lat_ns[i], burst_dur_ns[i], wr_words[i], rd_words[i]);
            end
            $fclose(fd);
        end else begin
            $display("ERROR: Could not open %s for writing", csv_path);
            total_err++;
        end

        if (total_err == 0)
            $display("ALL 8 XILINX FIFO GENERATOR PDF CASES PASSED");
        else
            $fatal(1, "XILINX FIFO BENCHMARK FAILED WITH %0d ERRORS", total_err);

        $finish;
    end
endmodule
