// White-box assertions inserted only in a temporary copy of config_fifo.
// Equal-width, one-bit words, depth 4, two actual CDC stages. clk2fflogic
// permits either clock to stop or advance and permits simultaneous edges.
// The reset bridges are bypassed and a common initial reset is required.
initial assume (!wrst_n);
always @* assume (wrst_n == rrst_n);

function [2:0] binary;
    input [2:0] gray;
    binary = {gray[2], ^gray[2:1], ^gray};
endfunction

// Distances are modulo twice the depth. A more recent synchronized peer
// pointer can only tighten the conservative bound in that clock domain.
wire [2:0] stored = wbin - rbin;
wire [2:0] w_first = wbin - binary(f_rgray1);
wire [2:0] w_second = wbin - binary(wq2_rptr);
wire [2:0] r_first = binary(f_wgray1) - rbin;
wire [2:0] r_second = binary(rq2_wptr) - rbin;
always @* begin
    assert (stored <= 4);
    assert (stored <= w_first && w_first <= w_second);
    assert (w_second <= wr_data_count && wr_data_count <= 4);
    assert (stored >= r_first && r_first >= r_second);
    assert (r_second >= core_rd_data_count);
    assert (full_reg == (wr_data_count == 4));
    assert (core_empty_reg == (core_rd_data_count == 0));
    assert (full == (!wrst_n || full_reg));
    assert (wr_accept == (wr_en && !full));
    assert (core_rd_accept == (rrst_n && core_rd_en && !core_empty_reg));
    if (wr_accept) assert (stored < 4);
    if (core_rd_accept) assert (stored > 0);
end

// Reference addresses advance on accepted operations only. Checking the
// source Gray codes avoids assuming one-bit changes at a slower destination.
reg [2:0] writes, reads, prev_wgray, prev_rgray;
reg [2:0] wr_seen, wr_delayed, rd_seen, rd_delayed;
reg ack, over, under, response;
always @(posedge wclk or negedge wrst_n)
    if (!wrst_n) begin
        writes <= 0;
        rd_seen <= 0;
        rd_delayed <= 0;
        prev_wgray <= 0;
        ack <= 0;
        over <= 0;
    end else begin
        writes <= writes + wr_accept;
        rd_seen <= reads;
        rd_delayed <= rd_seen;
        prev_wgray <= wptr;
        ack <= wr_en && !full;
        over <= wr_en && full;
    end
always @(posedge rclk or negedge rrst_n)
    if (!rrst_n) begin
        reads <= 0;
        wr_seen <= 0;
        wr_delayed <= 0;
        prev_rgray <= 0;
        under <= 0;
        response <= 0;
    end else begin
        reads <= reads + core_rd_accept;
        wr_seen <= writes;
        wr_delayed <= wr_seen;
        prev_rgray <= rptr;
        under <= rd_en && empty;
        response <= core_rd_accept;
    end
always @* begin
    assert (writes == wbin && reads == rbin);
    assert (binary(f_wgray1) == wr_seen && binary(rq2_wptr) == wr_delayed);
    assert (binary(f_rgray1) == rd_seen && binary(wq2_rptr) == rd_delayed);
    assert (binary(wptr) == writes && binary(rptr) == reads);
    assert ($onehot0(wptr ^ prev_wgray) && $onehot0(rptr ^ prev_rgray));
    assert (wr_ack == ack && overflow == over && underflow == under);
    if (!FWFT_MODE) begin
        assert (empty == (!rrst_n || core_empty_reg));
        assert (valid == response);
        assert (core_rd_en == rd_en);
    end else begin
        assert (valid == !empty);
        assert (rd_data_count == core_rd_data_count + f_fwft_occ);
        assert (rd_data_count <= 6);
    end
end

// Every address is checked because the stable choice is unconstrained.
// Keep a copy of its live word until the registered RAM response is checked,
// even if the writer later reuses that slot before the next read edge.
(* anyconst *) reg [1:0] slot;
reg word, expected_word, selected;
wire [1:0] offset = slot - reads[1:0];
always @(posedge wclk)
    if (wr_accept && slot == writes[1:0]) word <= din;
always @(posedge rclk or negedge rrst_n)
    if (!rrst_n) begin
        selected <= 0;
        expected_word <= 0;
    end else begin
        selected <= core_rd_accept && slot == reads[1:0];
        expected_word <= word;
    end
always @* begin
    if (offset < stored) assert (f_ram[slot] == word);
    if (selected) begin
        assert (mem_rdata == expected_word);
        if (!FWFT_MODE) assert (dout == expected_word);
    end
end
