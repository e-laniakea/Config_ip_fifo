`timescale 1ns/1ps
// =============================================================================
// Module : fifo_wptr_ctrl
// Purpose: Write-domain binary + Gray Style #2 pointer controller (Cummings
//          SNUG 2002 Rev 1.2) extended for symmetric & asymmetric widths,
//          synchronous/asynchronous mode, cycle-aligned wr_data_count,
//          almost_full, prog_full, wr_ack, and overflow.
// Compatible: Verilog-2001
// =============================================================================
module fifo_wptr_ctrl #(
    parameter integer FIFO_ASYNC       = 1,
    parameter integer ADDR_WIDTH       = 6,
    parameter integer WRITE_RATIO      = 1,
    parameter integer SUB_WIDTH        = 1,
    parameter integer WRITE_DEPTH      = 64,
    parameter integer PROG_FULL_THRESH = 48,
    parameter integer HIGH_PERFORMANCE = 0,
    parameter integer BRAM_PORT        = 0
) (
    input  wire                               wclk,
    input  wire                               wrst_n,
    input  wire                               wr_rst_busy,
    input  wire                               wr_en,
    input  wire [ADDR_WIDTH:0]                peer_rgray,     // Async: synced Gray rptr
    input  wire [ADDR_WIDTH:0]                peer_rbin_sync, // Sync : direct rbinnext

    output wire                               wr_accept,
    output wire [ADDR_WIDTH-1:0]              waddr,
    output reg  [SUB_WIDTH-1:0]               wsub,
    output reg  [ADDR_WIDTH:0]                wptr,           // Gray pointer (CDC)
    output reg  [ADDR_WIDTH:0]                wbin,           // Local binary pointer
    output wire [ADDR_WIDTH:0]                wbinnext,       // Next binary pointer
    output reg                                full_reg,
    output reg                                almost_full,
    output reg                                prog_full,
    output reg                                wr_ack,
    output reg                                overflow,
    output reg  [$clog2(WRITE_DEPTH+1)-1:0]   wr_data_count
);
    localparam integer GROUP_DEPTH = 1 << ADDR_WIDTH;
    localparam integer WR_CNT_W    = $clog2(WRITE_DEPTH + 1);
    localparam integer WRITE_SHIFT = (WRITE_RATIO > 1) ? $clog2(WRITE_RATIO) : 0;

    function [ADDR_WIDTH:0] gray2bin;
        input [ADDR_WIDTH:0] g;
        integer k;
        begin
            gray2bin[ADDR_WIDTH] = g[ADDR_WIDTH];
            for (k = ADDR_WIDTH - 1; k >= 0; k = k - 1)
                gray2bin[k] = gray2bin[k + 1] ^ g[k];
        end
    endfunction

    wire                  write_group_done;
    wire [SUB_WIDTH-1:0]  wsub_next;
    wire [ADDR_WIDTH:0]   wgraynext;
    wire [ADDR_WIDTH:0]   peer_rbin;
    wire [ADDR_WIDTH:0]   used_groups_next;
    wire [WR_CNT_W-1:0]   wr_cnt_next;
    wire                  wfull_next;

    assign wr_accept = wr_en & ~full_reg & ~wr_rst_busy;

    generate
        if (WRITE_RATIO > 1) begin : G_WR_SUB
            localparam [SUB_WIDTH-1:0] SUB_MAX = WRITE_RATIO - 1;
            assign write_group_done = wr_accept && (wsub == SUB_MAX);
            assign wsub_next        = wr_accept ? ((wsub == SUB_MAX) ? {SUB_WIDTH{1'b0}} : (wsub + 1'b1)) : wsub;
        end else begin : G_WR_NOSUB
            assign write_group_done = wr_accept;
            assign wsub_next        = {SUB_WIDTH{1'b0}};
        end
    endgenerate

    assign wbinnext  = wbin + {{ADDR_WIDTH{1'b0}}, write_group_done};
    assign wgraynext = (wbinnext >> 1) ^ wbinnext;

    generate
        if (FIFO_ASYNC != 0) begin : G_ASYNC_W
            assign peer_rbin        = gray2bin(peer_rgray);
            assign used_groups_next = wbinnext - peer_rbin;
            assign wfull_next       = (wgraynext == {~peer_rgray[ADDR_WIDTH:ADDR_WIDTH-1],
                                                      peer_rgray[ADDR_WIDTH-2:0]});
        end else begin : G_SYNC_W
            assign peer_rbin        = peer_rbin_sync;
            assign used_groups_next = wbinnext - peer_rbin;
            assign wfull_next       = (used_groups_next == GROUP_DEPTH[ADDR_WIDTH:0]);
        end
    endgenerate

    // Optional timing cut between remote pointer conversion and count
    // arithmetic. The local binary and sub-word registers already hold
    // the matching sample. Admission still uses the original comparison.
    wire [ADDR_WIDTH:0] count_groups;
    wire [SUB_WIDTH-1:0] count_sub;
    generate
        if (HIGH_PERFORMANCE != 0) begin : G_PIPE_COUNT
            reg [ADDR_WIDTH:0] peer_q;
            always @(posedge wclk or negedge wrst_n) begin
                if (!wrst_n) peer_q <= 0;
                else peer_q <= peer_rbin;
            end
            assign count_groups = wbin - peer_q;
            assign count_sub = wsub;
        end else begin : G_INLINE_COUNT
            assign count_groups = used_groups_next;
            assign count_sub = wsub_next;
        end
    endgenerate

    generate
        if (WRITE_RATIO > 1) begin : G_WCNT_ASYM
            assign wr_cnt_next = ({ {WRITE_SHIFT{1'b0}}, count_groups } << WRITE_SHIFT)
                               + { {(WR_CNT_W - SUB_WIDTH){1'b0}}, count_sub };
        end else begin : G_WCNT_SYM
            assign wr_cnt_next = count_groups;
        end
    endgenerate

    // Isolate the RAMB address and lane enable from asynchronous resets.
    // Sample next values on the original edge, without adding latency.
    // Until the reset bridge releases, the public interface masks full.
    generate
        if (BRAM_PORT != 0) begin : G_BRAM_PORT
            reg [ADDR_WIDTH-1:0] addr_q;
            always @(posedge wclk) begin
                addr_q   <= wrst_n ? wbinnext[ADDR_WIDTH-1:0] : 0;
                wsub     <= wrst_n ? wsub_next : 0;
                full_reg <= wrst_n && wfull_next;
            end
            assign waddr = addr_q;
        end else begin : G_DIST_PORT
            assign waddr = wbin[ADDR_WIDTH-1:0];
            always @(posedge wclk or negedge wrst_n) begin
                if (!wrst_n) begin
                    wsub <= 0;
                    full_reg <= 1'b0;
                end else begin
                    wsub <= wsub_next;
                    full_reg <= wfull_next;
                end
            end
        end
    endgenerate

    always @(posedge wclk or negedge wrst_n) begin
        if (!wrst_n) begin
            wbin          <= {(ADDR_WIDTH+1){1'b0}};
            wptr          <= {(ADDR_WIDTH+1){1'b0}};
            almost_full   <= 1'b0;
            prog_full     <= 1'b0;
            wr_ack        <= 1'b0;
            overflow      <= 1'b0;
            wr_data_count <= {WR_CNT_W{1'b0}};
        end else begin
            wbin          <= wbinnext;
            wptr          <= wgraynext;
            almost_full   <= (wr_cnt_next >= (WRITE_DEPTH - 1));
            prog_full     <= (wr_cnt_next >= PROG_FULL_THRESH);
            wr_ack        <= wr_accept;
            overflow      <= wr_en & (full_reg | wr_rst_busy);
            wr_data_count <= wr_cnt_next;
        end
    end

endmodule
