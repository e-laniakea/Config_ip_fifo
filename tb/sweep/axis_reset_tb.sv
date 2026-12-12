`timescale 1ns/1ps
// Independent-reset and backpressure regression for config_fifo_axis.
// A stalled beat belongs to M. Unpresented beats belong to the core.
module axis_reset_tb #(
    parameter integer FIFO_ASYNC = 1,
    parameter integer HIGH_PERFORMANCE = 0,
    parameter integer SYNC_STAGES = 2
);
    localparam integer DEPTH = 4;
    localparam integer CAP = DEPTH + 2;
    localparam integer PE = 1;
    localparam integer PF = DEPTH - 1;
    reg sclk=0, rclk=0, srstn=0, mrstn=0;
    reg svalid=0, mready=0;
    reg [20:0] sbeat=0;
    wire mclk = FIFO_ASYNC ? rclk : sclk;
    wire sready, mvalid, prog_full, prog_empty;
    wire [20:0] mbeat;
    wire [2:0] wc, rc;
    always #5 sclk = ~sclk;
    initial begin
        #0.5;
        forever #7 rclk = ~rclk;
    end

    config_fifo_axis #(
        .FIFO_ASYNC(FIFO_ASYNC), .DATA_WIDTH(16), .USER_WIDTH(2),
        .DEPTH(DEPTH), .SYNC_STAGES(SYNC_STAGES),
        .PROG_FULL_THRESH(PF), .PROG_EMPTY_THRESH(PE),
        .HIGH_PERFORMANCE(HIGH_PERFORMANCE)
    ) dut (
        .s_axis_aclk(sclk), .s_axis_aresetn(srstn),
        .s_axis_tdata(sbeat[15:0]), .s_axis_tkeep(sbeat[17:16]),
        .s_axis_tlast(sbeat[18]), .s_axis_tuser(sbeat[20:19]),
        .s_axis_tvalid(svalid), .s_axis_tready(sready),
        .m_axis_aclk(mclk), .m_axis_aresetn(mrstn),
        .m_axis_tdata(mbeat[15:0]), .m_axis_tkeep(mbeat[17:16]),
        .m_axis_tlast(mbeat[18]), .m_axis_tuser(mbeat[20:19]),
        .m_axis_tvalid(mvalid), .m_axis_tready(mready),
        .prog_full(prog_full), .prog_empty(prog_empty),
        .wr_data_count(wc), .rd_data_count(rc)
    );

    function automatic [20:0] beat(input integer tag);
        beat = {tag[2:1],tag[0],tag[1] ? 2'b01 : 2'b11,8'hC3,tag[7:0]};
    endfunction

    reg stalled=0;
    reg [20:0] held;
    integer accepted=0;
    always @(posedge mclk or negedge mrstn) begin
        if (!mrstn) stalled <= 0;
        else begin
            if (stalled && {mvalid,mbeat} !== {1'b1,held})
                $fatal(1,"Stalled M beat changed without M reset");
            if (mvalid && mready) accepted <= accepted+1;
            if (prog_empty !== (rc<=PE) || rc>CAP) $fatal(1,"Invalid M status");
            stalled <= mvalid && !mready;
            held <= mbeat;
        end
    end
    always @(posedge sclk) if (srstn && mrstn) begin
        if (prog_full !== (wc>=PF) || wc>DEPTH) $fatal(1,"Invalid S status");
    end

    task automatic send(input integer first, input integer n);
        for (integer i=0; i<n; i=i+1) begin
            @(negedge sclk);
            svalid=1;
            sbeat=beat(first+i);
            do @(posedge sclk); while (sready !== 1);
        end
        @(negedge sclk);
        svalid=0;
    endtask

    task automatic check_head(input integer tag, input integer count);
        if ({mvalid,mbeat} !== {1'b1,beat(tag)} || rc!==count)
            $fatal(1,"Expected tag %h count %d, got valid=%b beat=%h count=%0d",tag,count,mvalid,mbeat,rc);
    endtask

    // Every requested beat must already be valid. Check one beat per
    // clock as well as the optional one-cycle read count latency.
    task automatic drain(input integer head, input integer rest, input integer n);
        @(negedge mclk);
        mready=1;
        for (integer i=0; i<n; i=i+1) begin
            @(posedge mclk);
            check_head(i==0 ? head : rest+i-1,n-i+((HIGH_PERFORMANCE && i!=0) ? 1 : 0));
            #1;
            if (rc !== n-i-1+HIGH_PERFORMANCE)
                $fatal(1,"Read count mismatch after beat %0d: %0d",i,rc);
        end
        repeat (8) begin
            @(posedge mclk);
            if (mvalid !== 0) $fatal(1,"Duplicate or stale M beat");
        end
        @(negedge mclk);
        mready=0;
        if (rc!==0 || prog_empty!==1) $fatal(1,"Residual count after drain");
    endtask

    task automatic fill(input integer first);
        send(first,CAP);
        repeat (12) @(negedge mclk);
        check_head(first,CAP);
        if (sready!==0 || wc!==DEPTH || prog_full!==1)
            $fatal(1,"Wrong full state at DEPTH+2");
    endtask

    initial begin
        repeat (5) @(negedge mclk);
        srstn=1;
        mrstn=1;
        fill(8'h10);
        drain(8'h10,8'h11,CAP);

        // S-only reset, still stalled. Only the exposed beat survives.
        fill(8'hA5);
        srstn=0;
        #1;
        check_head(8'hA5,1);
        if (sready!==0 || wc!==0) $fatal(1,"S reset did not flush core");
        repeat (5) @(negedge mclk);
        srstn=1;
        send(8'h40,CAP-1);
        repeat (12) @(negedge mclk);
        check_head(8'hA5,CAP);
        drain(8'hA5,8'h40,CAP);

        // The retained beat can complete even while S remains in reset.
        fill(8'h50);
        srstn=0;
        drain(8'h50,0,1);
        srstn=1;

        // Pulse S between M edges while a response has not yet reached M.
        send(8'h60,1);
        wait (dut.ram_pending===1);
        #1;
        if (mvalid!==0) $fatal(1,"Expected an unpresented RAM response");
        srstn=0;
        #2 srstn=1;
        repeat (10) @(negedge mclk);
        if (mvalid!==0 || rc!==0) $fatal(1,"Unpresented response survived S reset");

        // A narrow S reset must not withdraw a presented beat either.
        fill(8'h70);
        #1 srstn=0;
        #2 srstn=1;
        repeat (8) @(negedge mclk);
        drain(8'h70,0,1);

        // M-only and common reset must discard even the presented beat.
        for (integer joint=0; joint<2; joint=joint+1) begin
            fill(8'h80);
            if (joint) srstn=0;
            mrstn=0;
            #1;
            if (mvalid!==0 || sready!==0 || rc!==0 || wc!==0)
                $fatal(1,"M reset failed to discard all data");
            repeat (4) @(negedge mclk);
            mrstn=1;
            srstn=1;
            send(8'h90,2);
            repeat (12) @(negedge mclk);
            drain(8'h90,8'h91,2);
        end
        if (accepted!==2*CAP+6) $fatal(1,"Unexpected transfer count %0d",accepted);
        $display("PASS axis_reset async=%0d high_performance=%0d sync_stages=%0d capacity=%0d transfers=%0d",
                 FIFO_ASYNC,HIGH_PERFORMANCE,SYNC_STAGES,CAP,accepted);
        $finish;
    end
    initial #30000 $fatal(1,"AXIS reset test timed out");
endmodule
