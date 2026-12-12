`timescale 1ns/1ps

// The two clocks come from one oscillator. The FIFO still uses its dual-clock
// Gray protocol. Keep normal STA on all demo control and snapshot crossings.
module fifo_backend (
    input wire clk, rst_n, rclk, rrst_n, req, wr,
    input wire [15:0] addr,
    input wire [31:0] wdata,
    output reg done,
    output reg [31:0] rdata,
    output reg error,
    output wire [3:0] led
);
    localparam [16:0] WORDS = 17'd65553;  // 128 complete address wraps, plus 17
    function [31:0] advance;
        input [31:0] x;
        reg [31:0] y;
        begin
            y = x ^ (x << 13);
            y = y ^ (y >> 17);
            advance = y ^ (y << 5);
        end
    endfunction

    reg running, finished, timed_out;
    reg [19:0] elapsed;
    reg [31:0] seed, tx;
    reg [16:0] nw;
    reg [9:0] first_full;
    reg released, start_read, prev_write, prev_over, write_fault, saw_over;
    wire full, ack, over, wbusy;
    wire empty, valid, under, rbusy;
    wire [31:0] dout;

    // Deliberately request exactly one write on full before releasing the reader.
    wire attempt = running && released && !wbusy &&
                   ((!full && nw < WORDS) || (full && !start_read));
    wire accepted = attempt && !full;
    wire rejected = attempt && full;

    (* ASYNC_REG="TRUE", SHREG_EXTRACT="NO" *) reg [2:0] arm_sync;
    reg started, read_done, read_fault, saw_under, stalled;
    reg [31:0] expect_word, digest, prev_dout;
    reg [16:0] nr, mismatches, first_bad;
    reg [15:0] rand16;
    reg [19:0] stalls;
    reg [4:0] drain;

    // Alternate sustained throughput and blocks with strong backpressure.
    wire take = (nr[11:10] == 2'b10) ? (&rand16[1:0]) : (|rand16[2:0]);
    wire pop = started && !read_done && nr < WORDS && valid && take;
    wire probe = started && !read_done && nr == WORDS && drain == 8;
    wire read_req = pop || probe;

    config_fifo #(
        .FIFO_ASYNC(1), .WRITE_WIDTH(32), .READ_WIDTH(32), .WRITE_DEPTH(512),
        .FWFT_MODE(1), .MEM_TYPE("BRAM"), .SYNC_STAGES(2), .RESET_SYNC_EN(1)
    ) u_fifo (
        .wclk(clk), .wrst_n(released), .wr_en(attempt), .din(tx),
        .full(full), .wr_ack(ack), .overflow(over), .wr_rst_busy(wbusy),
        .almost_full(), .prog_full(), .wr_data_count(),
        .rclk(rclk), .rrst_n(rrst_n), .rd_en(read_req), .dout(dout),
        .valid(valid), .empty(empty), .underflow(under), .rd_rst_busy(rbusy),
        .almost_empty(), .prog_empty(), .rd_data_count()
    );

    // The seed is stable throughout a run. It has already been held for the
    // entire initial fill by the time start_read propagates to this domain.
    always @(posedge rclk) begin
        if (!rrst_n) arm_sync <= 0;
        else arm_sync <= {arm_sync[1:0],start_read};
    end
    always @(posedge rclk) begin
        if (!rrst_n || rbusy) begin
            started <= 0;
            read_done <= 0;
            read_fault <= 0;
            saw_under <= 0;
            stalled <= 0;
            prev_dout <= 0;
            expect_word <= 0;
            digest <= 0;
            rand16 <= 16'hace1;
            nr <= 0;
            stalls <= 0;
            drain <= 0;
            mismatches <= 0;
            first_bad <= 17'h1ffff;
        end else if (!started) begin
            if (arm_sync[2]) begin
                started <= 1;
                expect_word <= seed;
            end
        end else if (!read_done) begin
            rand16 <= {rand16[14:0],rand16[15]^rand16[13]^rand16[12]^rand16[10]};
            if ((valid == empty) || (stalled && (!valid || prev_dout != dout)))
                read_fault <= 1;
            prev_dout <= dout;
            stalled <= valid && !read_req;
            if (under != (nr == WORDS && drain == 9)) read_fault <= 1;
            if (under) saw_under <= 1;
            if (valid && !read_req) stalls <= stalls + 1'b1;
            if (pop) begin
                nr <= nr + 1'b1;
                digest <= {digest[30:0],digest[31]} ^ dout;
                expect_word <= advance(expect_word);
                if (dout != expect_word) begin
                    mismatches <= mismatches + 1'b1;
                    if (mismatches == 0) first_bad <= nr;
                end
            end
            if (nr == WORDS) begin
                // Check for stray/duplicated data around the illegal read.
                if (!empty || valid) read_fault <= 1;
                drain <= drain + 1'b1;
                if (drain == 16) read_done <= 1;
            end
        end
    end

    // Acknowledge the stable read-domain snapshot with a three-stage level
    // crossing. The reader holds every result until the next FIFO reset.
    (* ASYNC_REG="TRUE", SHREG_EXTRACT="NO" *) reg [2:0] done_sync;
    always @(posedge clk) begin
        if (!rst_n) done_sync <= 0;
        else done_sync <= {done_sync[1:0],read_done};
    end
    reg [31:0] result_digest;
    reg [16:0] result_reads, result_errors, result_first;
    reg [19:0] result_stalls;
    reg result_fault, result_under;
    wire [7:0] status = {result_fault,write_fault,result_under,saw_over,
                         start_read,timed_out,finished,running};
    wire passed = finished && !timed_out && !write_fault && !result_fault &&
                  saw_over && result_under && first_full == 514 && nw == WORDS &&
                  result_reads == WORDS && result_errors == 0 && result_stalls != 0;
    assign led = {finished && !passed,passed,start_read,running};

    // Writing a nonzero seed at 0 starts one reset/fill/stream/drain cycle.
    wire launch = req && wr && addr == 0 && wdata != 0 && !running;
    always @(posedge clk) begin
        done <= 0;
        error <= 0;
        rdata <= 0;
        if (rst_n && req) begin
            done <= 1;
            if (wr) error <= !launch;
            else case (addr)
                16'h00: rdata <= {24'b0,status};
                16'h04: rdata <= {15'b0,nw};
                16'h08: rdata <= {15'b0,result_reads};
                16'h0c: rdata <= result_digest;
                16'h10: rdata <= {15'b0,result_errors};
                16'h14: rdata <= {15'b0,result_first};
                16'h18: rdata <= {22'b0,first_full};
                16'h1c: rdata <= {12'b0,result_stalls};
                16'h20: rdata <= {12'b0,elapsed};
                16'h24: rdata <= seed;
                default: error <= 1;
            endcase
        end
    end

    always @(posedge clk) begin
        if (!rst_n || launch) begin
            running <= rst_n && launch;
            finished <= 0;
            timed_out <= 0;
            released <= 0;
            elapsed <= 0;
            start_read <= 0;
            seed <= rst_n ? wdata : 0;
            tx <= rst_n ? wdata : 0;
            nw <= 0;
            first_full <= 0;
            prev_write <= 0;
            prev_over <= 0;
            write_fault <= 0;
            saw_over <= 0;
            result_digest <= 0;
            result_reads <= 0;
            result_errors <= 0;
            result_first <= 0;
            result_stalls <= 0;
            result_fault <= 0;
            result_under <= 0;
        end else if (running) begin
            elapsed <= elapsed + 1'b1;
            if (elapsed == 15) released <= 1;
            prev_write <= accepted;
            prev_over <= rejected;
            if (released && !wbusy) begin
                if (ack != prev_write || over != prev_over) write_fault <= 1;
                if (over) saw_over <= 1;
                if (accepted) begin
                    nw <= nw + 1'b1;
                    tx <= advance(tx);
                end
                if (rejected) begin
                    first_full <= nw[9:0];
                    start_read <= 1;
                end
            end
            if (start_read && done_sync[2]) begin
                running <= 0;
                finished <= 1;
                result_digest <= digest;
                result_reads <= nr;
                result_errors <= mismatches;
                result_first <= first_bad;
                result_stalls <= stalls;
                result_fault <= read_fault;
                result_under <= saw_under;
            end else if (elapsed == 20'hffffe) begin
                timed_out <= 1;
                running <= 0;
                finished <= 1;
                released <= 0;
            end
        end
    end
endmodule
