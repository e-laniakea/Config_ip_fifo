// A reference queue of visible words plus one outstanding RAM request.
// The queue sees the corresponding core_dout on the next rclk edge.
reg [1:0] visible;
reg pending;
reg [DATA_WIDTH-1:0] first, second;
wire pop = rd_en && visible != 0 && !rd_rst_busy;
wire [1:0] retained = visible - pop;
wire request = !core_empty && !rd_rst_busy && retained + pending < 2;
always @(posedge rclk or negedge rrst_n) begin
    if (!rrst_n) begin
        visible <= 0;
        pending <= 0;
        first <= 0;
        second <= 0;
    end else begin
        pending <= request;
        visible <= retained + pending;
        if (pending && !retained) first <= core_dout;
        else if (pop) first <= second;
        if (pending && retained == 1) second <= core_dout;
    end
end
always @* begin
    assert (visible + pending <= 2);
    assert (adapter_occ == visible + pending);
    assert (valid == (visible != 0) && empty == (visible == 0));
    assert (pending == ram_valid && skid_valid == (visible == 2));
    assert (request == core_rd_en);
    if (visible > 0) assert (dout == first);
    if (visible == 2) assert (skid_data == second);
end
