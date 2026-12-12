`timescale 1ns/1ps
// =============================================================================
// Module : fifo_rptr_ctrl
// Purpose: Read-domain binary + Gray Style #2 pointer controller (Cummings
//          SNUG 2002 Rev 1.2) extended for symmetric & asymmetric widths,
//          synchronous/asynchronous mode, cycle-aligned rd_data_count,
//          almost_empty, prog_empty, and registered valid pulse.
// Compatible: Verilog-2001
// =============================================================================
module fifo_rptr_ctrl #(
    parameter integer FIFO_ASYNC        = 1,
    parameter integer ADDR_WIDTH        = 6,
    parameter integer READ_RATIO        = 1,
    parameter integer SUB_WIDTH         = 1,
    parameter integer READ_DEPTH        = 64,
    parameter integer PROG_EMPTY_THRESH = 8,
    parameter integer HIGH_PERFORMANCE = 0,
    parameter integer BRAM_PORT        = 0
) (
    input  wire                              rclk,
    input  wire                              rrst_n,
    input  wire                              rd_rst_busy,
    input  wire                              rd_en,
    input  wire [ADDR_WIDTH:0]               peer_wgray,     // Async: synced Gray wptr
    input  wire [ADDR_WIDTH:0]               peer_wbin_sync, // Sync : direct wbinnext

    output wire                              rd_accept,
    output wire [ADDR_WIDTH-1:0]             raddr,
    output reg  [SUB_WIDTH-1:0]              rsub,
    output reg  [ADDR_WIDTH:0]               rptr,           // Gray pointer (CDC)
    output reg  [ADDR_WIDTH:0]               rbin,           // Local binary pointer
    output wire [ADDR_WIDTH:0]               rbinnext,       // Next binary pointer
    output reg                               empty_reg,
    output reg                               almost_empty,
    output reg                               prog_empty,
    output reg                               valid_reg,
    output reg  [$clog2(READ_DEPTH+1)-1:0]   rd_data_count
);
    localparam integer RD_CNT_W   = $clog2(READ_DEPTH + 1);
    localparam integer READ_SHIFT = (READ_RATIO > 1) ? $clog2(READ_RATIO) : 0;

    function [ADDR_WIDTH:0] gray2bin;
        input [ADDR_WIDTH:0] g;
        integer k;
        begin
            gray2bin[ADDR_WIDTH] = g[ADDR_WIDTH];
            for (k = ADDR_WIDTH - 1; k >= 0; k = k - 1)
                gray2bin[k] = gray2bin[k + 1] ^ g[k];
        end
    endfunction

    wire                  read_group_done;
    wire [SUB_WIDTH-1:0]  rsub_next;
    wire [ADDR_WIDTH:0]   rgraynext;
    wire [ADDR_WIDTH:0]   peer_wbin;
    wire [ADDR_WIDTH:0]   avail_groups_next;
    wire [RD_CNT_W-1:0]   rd_cnt_next;
    wire                  rempty_next;

    assign rd_accept = rd_en & ~empty_reg & ~rd_rst_busy;

    generate
        if (READ_RATIO > 1) begin : G_RD_SUB
            localparam [SUB_WIDTH-1:0] SUB_MAX = READ_RATIO - 1;
            assign read_group_done = rd_accept && (rsub == SUB_MAX);
            assign rsub_next       = rd_accept ? ((rsub == SUB_MAX) ? {SUB_WIDTH{1'b0}} : (rsub + 1'b1)) : rsub;
        end else begin : G_RD_NOSUB
            assign read_group_done = rd_accept;
            assign rsub_next       = {SUB_WIDTH{1'b0}};
        end
    endgenerate

    assign rbinnext  = rbin + {{ADDR_WIDTH{1'b0}}, read_group_done};
    assign rgraynext = (rbinnext >> 1) ^ rbinnext;

    generate
        if (FIFO_ASYNC != 0) begin : G_ASYNC_R
            assign peer_wbin         = gray2bin(peer_wgray);
            assign avail_groups_next = peer_wbin - rbinnext;
            assign rempty_next       = (rgraynext == peer_wgray);
        end else begin : G_SYNC_R
            assign peer_wbin         = peer_wbin_sync;
            assign avail_groups_next = peer_wbin - rbinnext;
            assign rempty_next       = (rbinnext == peer_wbin);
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
            always @(posedge rclk or negedge rrst_n) begin
                if (!rrst_n) peer_q <= 0;
                else peer_q <= peer_wbin;
            end
            assign count_groups = peer_q - rbin;
            assign count_sub = rsub;
        end else begin : G_INLINE_COUNT
            assign count_groups = avail_groups_next;
            assign count_sub = rsub_next;
        end
    endgenerate

    generate
        if (READ_RATIO > 1) begin : G_RCNT_ASYM
            assign rd_cnt_next = ({ {READ_SHIFT{1'b0}}, count_groups } << READ_SHIFT)
                               - { {(RD_CNT_W - SUB_WIDTH){1'b0}}, count_sub };
        end else begin : G_RCNT_SYM
            assign rd_cnt_next = count_groups;
        end
    endgenerate

    // The BRAM read port follows only synchronous address and enable FFs.
    // Public valid/empty remain masked by the original reset logic.
    generate
        if (BRAM_PORT != 0) begin : G_BRAM_PORT
            reg [ADDR_WIDTH-1:0] addr_q;
            always @(posedge rclk) begin
                addr_q    <= rrst_n ? rbinnext[ADDR_WIDTH-1:0] : 0;
                empty_reg <= !rrst_n || rempty_next;
            end
            assign raddr = addr_q;
        end else begin : G_DIST_PORT
            assign raddr = rbin[ADDR_WIDTH-1:0];
            always @(posedge rclk or negedge rrst_n) begin
                if (!rrst_n) empty_reg <= 1'b1;
                else         empty_reg <= rempty_next;
            end
        end
    endgenerate

    always @(posedge rclk or negedge rrst_n) begin
        if (!rrst_n) begin
            rbin          <= {(ADDR_WIDTH+1){1'b0}};
            rptr          <= {(ADDR_WIDTH+1){1'b0}};
            rsub          <= {SUB_WIDTH{1'b0}};
            almost_empty  <= 1'b1;
            prog_empty    <= 1'b1;
            valid_reg     <= 1'b0;
            rd_data_count <= {RD_CNT_W{1'b0}};
        end else begin
            rbin          <= rbinnext;
            rptr          <= rgraynext;
            rsub          <= rsub_next;
            almost_empty  <= (rd_cnt_next <= 1);
            prog_empty    <= (rd_cnt_next <= PROG_EMPTY_THRESH);
            valid_reg     <= rd_accept;
            rd_data_count <= rd_cnt_next;
        end
    end

endmodule
