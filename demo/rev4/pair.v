`timescale 1ns/1ps
// Word layout shared by the UVM driver and the hardware register file.
// Stimulus [16:6] = {TUSER, TLAST, TKEEP, TDATA}, [5:2] = ready, valid,
// M reset_n, S reset_n. [1:0] select rising edges of M and S clocks.
module fifo_rev4_pair #(parameter integer SLOT=0) (
    input wire wc,rc,
    input wire [16:0] stim,
    output wire [41:0] result
);
    for (genvar i=0; i<2; i=i+1) begin : memory
        wire [2:0] wc_count,rc_count;
        wire ready,valid,pe,pf;
        wire [10:0] payload;
        localparam [47:0] STYLE = i ? "BRAM" : "LUTRAM";
        config_fifo_axis #(
            .FIFO_ASYNC((SLOT>>2)&1), .SYNC_STAGES(2+((SLOT>>1)&1)),
            .HIGH_PERFORMANCE(SLOT&1), .DATA_WIDTH(8), .DEPTH(4),
            .PROG_EMPTY_THRESH(0), .MEM_TYPE(STYLE)
        ) axis (
            .s_axis_aclk(wc),.s_axis_aresetn(stim[2]),
            .s_axis_tvalid(stim[4]),.s_axis_tready(ready),
            .s_axis_tdata(stim[13:6]),.s_axis_tkeep(stim[14]),
            .s_axis_tlast(stim[15]),.s_axis_tuser(stim[16]),
            .m_axis_aclk(rc),.m_axis_aresetn(stim[3]),
            .m_axis_tvalid(valid),.m_axis_tready(stim[5]),
            .m_axis_tdata(payload[7:0]),.m_axis_tkeep(payload[8]),
            .m_axis_tlast(payload[9]),.m_axis_tuser(payload[10]),
            .wr_data_count(wc_count),.rd_data_count(rc_count),
            .prog_full(pf),.prog_empty(pe)
        );
        assign result[21*i+:21]={valid ? payload : 11'b0,wc_count,rc_count,pf,pe,ready,valid};
    end
endmodule
