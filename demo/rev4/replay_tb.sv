`timescale 1ns/1ps
module replay_tb;
    reg clk=0,rst_n=0;
    always #10 clk=~clk;
    // Model the enable sampling of the two hardware BUFGCEs.
    wire [1:0] ce;
    reg [1:0] active=0;
    always @(negedge clk) active<=ce;
    wire wc=clk & active[0];
    wire rc=clk & active[1];
    reg req=0,wr=0;
    reg [15:0] addr=0;
    reg [31:0] wdata=0;
    wire done,error;
    wire [31:0] rdata;
    wire [3:0] led;
    fifo_rev4_ctrl dut(clk,rst_n,wc,rc,ce,req,wr,addr,wdata,done,error,rdata,led);
    integer file,status,slot,step,pins,lut,bram,total=0;
    task automatic request(input bit write,input [15:0] a,input [31:0] value);
        @(negedge clk);
        req=1;wr=write;addr=a;wdata=write?value:0;
        @(negedge clk);req=0;
        while(!done) @(negedge clk);
        if(error || (!write && rdata!==value))
            $fatal(1,"slot=%0d step=%0d addr=%0d expected=%h got=%h error=%d",slot,step,a,value,rdata,error);
    endtask
    initial begin
        file=$fopen("vectors.txt","r");
        if(!file) $fatal(1,"vectors missing");
        repeat(5) @(negedge clk);
        rst_n=1;
        while(!$feof(file)) begin
            status=$fscanf(file,"%d %d %h %h %h\n",slot,step,pins,lut,bram);
            if(status!=5) $fatal(1,"bad vector");
            if(step==1) begin
                request(1,0,slot);
                request(0,0,slot);
            end
            request(1,4,pins);
            request(0,8,lut);
            request(0,12,bram);
            request(0,16,pins);
            total=total+1;
        end
        $display("PASS UART backend: %0d events",total);
        $finish;
    end
    initial #10000000 $fatal(1,"timeout");
endmodule
