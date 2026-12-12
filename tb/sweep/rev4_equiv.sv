`timescale 1ns/1ps
// Compare the BRAM port-control change to the original distributed datapath.
// The matrix bench independently checks lane ordering and expected payloads.
module rev4_compare #(parameter integer ID=0)(output reg done);
    localparam integer A=ID&1, F=(ID>>1)&1, H=(ID>>2)&1, RS=(ID>>3)&1;
    localparam integer SIZE=ID>>4;
    localparam integer WW=SIZE>3 ? 8<<(SIZE-3) : 8;
    localparam integer RW=SIZE<4 ? 8<<SIZE : 8;
    localparam integer WD=(RW>WW) ? (RW/WW)*8 : 8;
    localparam integer RD=WD*WW/RW;
    reg wc=0,other=0,rst=0,we=0,re=0;
    reg [WW-1:0] data=0;
    always #5 wc=~wc;
    initial begin #1; forever #7 other=~other;end
    wire rc=A ? other : wc;
    wire [RW-1:0] dout[0:1];
    wire [5:0] w[0:1],r[0:1];
    wire [$clog2(WD+1)-1:0] wn[0:1];
    wire [$clog2(RD+1)-1:0] rn[0:1];
    for(genvar k=0;k<2;k=k+1) begin: mem
        localparam [47:0] STYLE=k ? "BRAM" : "LUTRAM";
        config_fifo #(.FIFO_ASYNC(A),.FWFT_MODE(F),.HIGH_PERFORMANCE(H),.RESET_SYNC_EN(RS),
           .MEM_TYPE(STYLE),.WRITE_WIDTH(WW),.READ_WIDTH(RW),.WRITE_DEPTH(WD),
           .FIRST_WORD_MSB((ID/3)%2),.SYNC_STAGES(2+(ID/5)%2))
          dut(.wclk(wc),.rclk(rc),.wrst_n(rst),.rrst_n(rst),.din(data),.wr_en(we),.rd_en(re),
              .dout(dout[k]),.wr_data_count(wn[k]),.rd_data_count(rn[k]),
              .wr_rst_busy(w[k][5]),.full(w[k][4]),.almost_full(w[k][3]),.prog_full(w[k][2]),
              .wr_ack(w[k][1]),.overflow(w[k][0]),.rd_rst_busy(r[k][5]),.empty(r[k][4]),
              .almost_empty(r[k][3]),.prog_empty(r[k][2]),.valid(r[k][1]),.underflow(r[k][0]));
    end
    integer nw=0,nr=0,push=0,pop=0,blocked=0;
    reg [63:0] rng=64'hf154d811add3b9af ^ ID;
    always @(negedge wc) begin
        nw=nw+1;
        we=(nw<500 && (nw%9!=3));
        rng={rng[62:0],rng[63]^rng[62]^rng[60]^rng[59]};
        data=rng;
    end
    always @(negedge rc) begin
        nr=nr+1;
        re=nr>115 && (nr%7!=4 || nw>500);
    end
    always @(posedge wc) begin
        if(!w[1][5]) begin
            if(mem[1].dut.port_we!==mem[1].dut.wr_accept)
                $fatal(1,"%m RAM write without admission or lost write");
            if(mem[1].dut.wr_accept) push=push+1;
            if(w[1][4] && we) blocked=blocked+1;
        end
        #1;
        if({w[0],wn[0]}!=={w[1],wn[1]}) $fatal(1,"%m write state divergence");
    end
    always @(posedge rc) begin
        #1;
        if({r[0],rn[0]}!=={r[1],rn[1]}) $fatal(1,"%m read state divergence");
        if(r[1][1]) begin
            if(dout[0]!==dout[1] || ^dout[1]===1'bx) $fatal(1,"%m payload divergence");
            pop=pop+1;
        end
    end
    initial begin
        done=0;
        #43 rst=1;
        // A full common reset that also qualifies for an external reset bridge.
        #1520 rst=0;
        #70 rst=1;
        if(RS) begin
            // Narrow pulse while the two clock trees remain active.
            #705 rst=0;
            #2 rst=1;
        end
        wait(nw>=660);
        if(!push || !pop || !blocked) $fatal(1,"%m vacuous check");
        done=1;
    end
endmodule
module rev4_equiv;
    wire [111:0] done;
    for(genvar i=0;i<112;i=i+1) begin : cases
        rev4_compare #(.ID(i)) c(done[i]);
    end
    initial begin
        wait(&done);
        $display("PASS 112 BRAM/LUTRAM pairs, 7 ratios x sync/async x Std/FWFT x HP0/1 x reset bridge on/off");
        $finish;
    end
    initial #8000 $fatal(1,"timeout");
endmodule
