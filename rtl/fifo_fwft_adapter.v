`timescale 1ns/1ps
// =============================================================================
// Module : fifo_fwft_adapter
// Purpose: 2-entry prefetch / skid-buffer adapter converting a 1-cycle
//          synchronous-read BRAM/LUT-RAM Standard FIFO core into a zero-bubble,
//          100%-throughput First-Word-Fall-Through (FWFT) FIFO.
//
//          Invariant: (out_valid + skid_valid + ram_valid) <= 2 on every cycle,
//          and total word count (core_rd_data_count + adapter_occ) is conserved
//          exactly across every prefetch transition.
// Compatible: Verilog-2001
// =============================================================================
module fifo_fwft_adapter #(
    parameter integer DATA_WIDTH = 32
) (
    input  wire                  rclk,
    input  wire                  rrst_n,
    input  wire                  rd_rst_busy,

    // Core Standard-FIFO read interface (1-cycle synchronous read latency)
    input  wire                  core_empty,
    input  wire [DATA_WIDTH-1:0] core_dout,
    output wire                  core_rd_en,

    // User FWFT read interface (0-cycle read latency when empty == 0)
    input  wire                  rd_en,
    output wire [DATA_WIDTH-1:0] dout,
    output wire                  empty,
    output wire                  valid,
    output wire [1:0]            adapter_occ
);
    reg                  out_valid;
    reg                  skid_valid;
    reg                  ram_valid;
    reg [DATA_WIDTH-1:0] out_data;
    reg [DATA_WIDTH-1:0] skid_data;

    wire       user_pop = rd_en && out_valid && !rd_rst_busy;
    wire [1:0] cur_occ  = {1'b0, out_valid} + {1'b0, skid_valid} + {1'b0, ram_valid};
    wire [1:0] next_occ = cur_occ - {1'b0, user_pop};

    assign core_rd_en  = !core_empty && !rd_rst_busy && (next_occ < 2'd2);
    assign dout        = out_data;
    assign empty       = ~out_valid;
    assign valid       = out_valid;
    assign adapter_occ = cur_occ;

    always @(posedge rclk or negedge rrst_n) begin
        if (!rrst_n) begin
            out_valid  <= 1'b0;
            skid_valid <= 1'b0;
            ram_valid  <= 1'b0;
            out_data   <= {DATA_WIDTH{1'b0}};
            skid_data  <= {DATA_WIDTH{1'b0}};
        end else begin
            ram_valid <= core_rd_en;

            if (!out_valid) begin
                if (ram_valid) begin
                    out_valid <= 1'b1;
                    out_data  <= core_dout;
                end
            end else begin
                if (user_pop) begin
                    if (skid_valid) begin
                        out_valid  <= 1'b1;
                        out_data   <= skid_data;
                        skid_valid <= 1'b0;
                    end else if (ram_valid) begin
                        out_valid  <= 1'b1;
                        out_data   <= core_dout;
                    end else begin
                        out_valid  <= 1'b0;
                    end
                end else begin
                    if (ram_valid) begin
                        skid_valid <= 1'b1;
                        skid_data  <= core_dout;
                    end
                end
            end
        end
    end

endmodule
