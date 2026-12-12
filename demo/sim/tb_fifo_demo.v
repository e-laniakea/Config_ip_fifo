`timescale 1ns/1ps
// Register-level replay of the same nonzero seeds used on hardware.
// The consumer starts with a phase offset and a rounded 75 MHz period.
module tb_fifo_demo;
    reg clk=0, rclk=0, rst_n=0, rrst_n=0;
    reg req=0, wr=0;
    reg [15:0] addr=0;
    reg [31:0] wdata=0;
    wire done,error;
    wire [31:0] rdata;
    wire [3:0] led;
    fifo_backend dut(clk,rst_n,rclk,rrst_n,req,wr,addr,wdata,done,rdata,error,led);
    always #10 clk=~clk;
    initial begin
        #2;
        forever #6.667 rclk=~rclk;
    end
    task bus;
        input write;
        input [15:0] index;
        input [31:0] data;
        input bad;
        begin
            @(negedge clk);
            addr=index;
            wdata=data;
            req=1;
            wr=write;
            @(negedge clk);
            req=0;
            if (done !== 1 || error !== bad || ^rdata === 1'bx)
                $fatal(1,"Invalid handshake at %h, result=%h error=%b",addr,rdata,error);
        end
    endtask

    reg [31:0] metrics [0:9];
    integer i;
    task trial;
        input [31:0] seed;
        begin
            bus(1,0,seed,0);
            bus(1,0,seed,1);
            bus(0,0,0,0);
            if (rdata[0] !== 1) $fatal(1,"Run did not start");
            while(rdata[0]) begin
                repeat(200) @(posedge clk);
                bus(0,0,0,0);
            end
            for (i=0;i<=9;i=i+1) begin
                bus(0,i*4,0,0);
                metrics[i]=rdata;
            end
            $display("RESULT %h %h %h %h %h %h %h %h %h %h",metrics[0],metrics[1],metrics[2],
                     metrics[3],metrics[4],metrics[5],metrics[6],metrics[7],metrics[8],metrics[9]);
            if (metrics[0] !== 32'h3a || metrics[1] !== 65553 || metrics[2] !== 65553 ||
                metrics[4] !== 0 || metrics[5] !== 17'h1ffff || metrics[6] !== 514 ||
                metrics[7] == 0 || metrics[8] < 65553 || metrics[9] !== seed || led !== 4'b0110)
                $fatal(1,"Bad self-test, seed=%h",seed);
        end
    endtask
    initial begin
        #30000000;
        $fatal(1,"Simulation timeout");
    end
    initial begin
        repeat(10) @(negedge clk);
        rst_n=1;
        @(negedge rclk);
        rrst_n=1;
        bus(1,0,0,1);
        bus(1,4,1,1);
        bus(0,16'h0028,0,1);
        trial(32'h1);
        trial(32'hd00dfeed);
        trial(32'hffffffff);
        $display("PASS tb_fifo_demo");
        $finish;
    end
endmodule
