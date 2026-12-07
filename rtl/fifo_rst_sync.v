`timescale 1ns/1ps
// =============================================================================
// Module : fifo_rst_sync
// Purpose: Asynchronous-assert, synchronous-deassert reset synchronizer
//          (per Cummings & Mills SNUG 2002 / cdc.pdf Section 5.5).
//          Asserts rst_busy while in reset and for STAGES clock edges after
//          async_rst_n releases, preventing recovery/removal metastability.
// Compatible: Verilog-2001
// =============================================================================
module fifo_rst_sync #(
    parameter integer STAGES = 2   // >= 2
) (
    input  wire clk,
    input  wire async_rst_n,       // Active-low asynchronous reset input
    output wire sync_rst_n,        // Active-low reset (async assert, sync deassert)
    output wire rst_busy           // Active-high reset-in-progress indicator
);
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *)
    reg [STAGES-1:0] rst_pipe;

    always @(posedge clk or negedge async_rst_n) begin
        if (!async_rst_n)
            rst_pipe <= {STAGES{1'b0}};
        else
            rst_pipe <= {rst_pipe[STAGES-2:0], 1'b1};
    end

    assign sync_rst_n = rst_pipe[STAGES-1];
    assign rst_busy   = ~rst_pipe[STAGES-1];

endmodule
