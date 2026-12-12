`timescale 1ns/1ps
// Behavioral clocks for top-level selector/mux checks only. No PLL jitter model.
module PLLE2_BASE #(parameter CLKIN1_PERIOD=20, CLKFBOUT_MULT=20, CLKOUT0_DIVIDE=20, CLKOUT1_DIVIDE=10)
    (input CLKIN1,CLKFBIN,RST,PWRDWN,output CLKFBOUT,LOCKED,CLKOUT0,output reg CLKOUT1=0);
    assign CLKOUT0=CLKIN1;
    assign CLKFBOUT=CLKIN1;
    assign LOCKED=!RST && !PWRDWN;
    always #5 CLKOUT1=~CLKOUT1;
endmodule
module BUFG(input I,output O);assign O=I;endmodule

module sync_mux_check #(parameter integer BANK=0)(input wire root,reset_n,output reg done=0);
    localparam integer N=BANK==3 ? 32 : 8;
    reg [15:0] address;
    reg [31:0] expected[0:N-1];
    wire [31:0] value;
    wire valid,error;
    initial $readmemh($sformatf("fs%0d.hex",BANK),expected);
    if(BANK==3) begin : base
        sync_base dut(root,reset_n,1'b1,,);
        initial begin
            force dut.req=1;
            force dut.wr=0;
            force dut.addr=address;
        end
        assign value=dut.resp;
        assign valid=dut.done;
        assign error=dut.error;
    end else begin : extra
        sync_batch #(.BANK(BANK)) dut(root,reset_n,1'b1,,);
        initial begin
            force dut.req=1;
            force dut.wr=0;
            force dut.addr=address;
        end
        assign value=dut.resp;
        assign valid=dut.done;
        assign error=dut.error;
    end
    initial begin
        address=0;
        repeat(800) @(posedge root);
        for(integer i=0;i<N;i=i+1) begin
            @(negedge root);address=i*4;
            @(posedge root);#1;
            if(valid!==1 || error!==0 || value!==expected[i])
                $fatal(1,"bank %0d slot %0d expected %h got %h",BANK,i,expected[i],value);
        end
        $display("PASS fs%0d selector and readback, %0d status words",BANK,N);
        done=1;
    end
endmodule
module sync_tb;
    reg root=0, reset_n=0;
    always #10 root=~root;
    initial #95 reset_n=1;
    wire [3:0] done;
    for(genvar i=0;i<4;i=i+1) begin: banks
        sync_mux_check #(.BANK(i)) bank(root,reset_n,done[i]);
    end
    initial begin wait(&done);$finish;end
    initial #25000 $fatal(1,"timeout");
endmodule
