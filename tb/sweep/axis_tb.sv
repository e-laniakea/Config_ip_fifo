`timescale 1ns/1ps
// =============================================================================
// Module : axis_tb
// Purpose: Verification testbench for config_fifo_axis (AXI4-Stream CDC FIFO)
//          with random upstream bubbles, random downstream backpressure,
//          tlast/tkeep/tuser preservation, and AXI4-Stream stability assertions.
// =============================================================================
module axis_tb;
    localparam int DATA_W = 32;
    localparam int USER_W = 4;
    localparam int DEPTH  = 32;
    localparam int NBEATS = 200;

    bit s_clk = 0, m_clk = 0;
    always #5.0 s_clk = ~s_clk;
    initial begin #1.7; forever #6.5 m_clk = ~m_clk; end

    reg               s_rstn = 0, m_rstn = 0;
    reg  [DATA_W-1:0] s_tdata = 0;
    reg  [3:0]        s_tkeep = 4'hF;
    reg               s_tlast = 0;
    reg  [USER_W-1:0] s_tuser = 0;
    reg               s_tvalid = 0;
    wire              s_tready;

    wire [DATA_W-1:0] m_tdata;
    wire [3:0]        m_tkeep;
    wire              m_tlast;
    wire [USER_W-1:0] m_tuser;
    wire              m_tvalid;
    reg               m_tready = 0;

    config_fifo_axis #(
        .FIFO_ASYNC (1),
        .DATA_WIDTH (DATA_W),
        .USER_WIDTH (USER_W),
        .DEPTH      (DEPTH),
        .MEM_TYPE   ("BRAM")
    ) dut (
        .s_axis_aclk    (s_clk),
        .s_axis_aresetn (s_rstn),
        .s_axis_tdata   (s_tdata),
        .s_axis_tkeep   (s_tkeep),
        .s_axis_tlast   (s_tlast),
        .s_axis_tuser   (s_tuser),
        .s_axis_tvalid  (s_tvalid),
        .s_axis_tready  (s_tready),
        .prog_full      (),
        .wr_data_count  (),
        .m_axis_aclk    (m_clk),
        .m_axis_aresetn (m_rstn),
        .m_axis_tdata   (m_tdata),
        .m_axis_tkeep   (m_tkeep),
        .m_axis_tlast   (m_tlast),
        .m_axis_tuser   (m_tuser),
        .m_axis_tvalid  (m_tvalid),
        .m_axis_tready  (m_tready),
        .prog_empty     (),
        .rd_data_count  ()
    );

    typedef struct packed {
        logic [USER_W-1:0] user;
        logic              last;
        logic [3:0]        keep;
        logic [DATA_W-1:0] data;
    } beat_t;

    beat_t exp_q[$];
    int rx_cnt = 0;

    // Master AXI4-Stream stability assertion
    bit    prev_stall = 0;
    beat_t prev_beat  = '0;
    always @(posedge m_clk) begin
        if (!m_rstn) begin
            prev_stall <= 0;
        end else begin
            if (prev_stall) begin
                if (!m_tvalid || {m_tuser, m_tlast, m_tkeep, m_tdata} !== prev_beat)
                    $fatal(1, "AXIS stability violated on m_axis!");
            end
            prev_stall <= (m_tvalid && !m_tready);
            prev_beat  <= {m_tuser, m_tlast, m_tkeep, m_tdata};

            if (m_tvalid && m_tready) begin
                beat_t eb;
                if (exp_q.size() == 0) $fatal(1, "Unexpected m_axis beat!");
                eb = exp_q.pop_front();
                if ({m_tuser, m_tlast, m_tkeep, m_tdata} !== eb)
                    $fatal(1, "AXIS payload mismatch at beat %0d", rx_cnt);
                rx_cnt++;
            end
        end
    end

    initial begin
        repeat (6) @(posedge s_clk);
        repeat (6) @(posedge m_clk);
        @(negedge s_clk);
        s_rstn = 1; m_rstn = 1;
        repeat (4) @(posedge s_clk);

        fork
            begin
                for (int i = 0; i < NBEATS; i++) begin
                    if ($urandom_range(0, 99) < 25) begin
                        @(negedge s_clk); s_tvalid = 0;
                        repeat ($urandom_range(1, 3)) @(posedge s_clk);
                    end
                    @(negedge s_clk);
                    s_tdata  = 32'hCAFE_0000 | i;
                    s_tkeep  = (i % 16 == 15) ? 4'h7 : 4'hF;
                    s_tlast  = (i % 16 == 15);
                    s_tuser  = i[3:0];
                    s_tvalid = 1;
                    do @(posedge s_clk); while (!s_tready);
                    exp_q.push_back({s_tuser, s_tlast, s_tkeep, s_tdata});
                end
                @(negedge s_clk); s_tvalid = 0;
            end
            begin
                while (rx_cnt < NBEATS) begin
                    @(negedge m_clk);
                    m_tready = ($urandom_range(0, 99) >= 35);
                    @(posedge m_clk);
                end
                @(negedge m_clk); m_tready = 0;
            end
        join

        repeat (8) @(posedge m_clk);
        if (rx_cnt != NBEATS || exp_q.size() != 0)
            $fatal(1, "AXIS incomplete: rx=%0d q=%0d", rx_cnt, exp_q.size());
        $display("PASS config_fifo_axis (%0d beats with random bubbles & backpressure)", rx_cnt);
        $finish;
    end
endmodule
