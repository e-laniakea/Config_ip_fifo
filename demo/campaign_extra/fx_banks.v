// Generated from the original regression configurations by configurations.py.
`timescale 1ns/1ps
module fx_bank1(input wire wc,rc, input wire [5:0] slot,
 input wire [3:0] pins, input wire [255:0] din, output wire [287:0] response);
    wire [287:0] y0;
    fx_fifo #(1,8,8,16,0,2,1,"LUTRAM") u0(wc,rc,slot==6'd0,pins,din,y0);
    wire [287:0] y1;
    fx_fifo #(1,8,8,16,1,2,1,"LUTRAM") u1(wc,rc,slot==6'd1,pins,din,y1);
    wire [287:0] y2;
    fx_fifo #(1,32,32,64,0,2,1,"BRAM") u2(wc,rc,slot==6'd2,pins,din,y2);
    wire [287:0] y3;
    fx_fifo #(1,32,32,64,1,2,1,"BRAM") u3(wc,rc,slot==6'd3,pins,din,y3);
    wire [287:0] y4;
    fx_fifo #(1,32,32,64,1,3,1,"BRAM") u4(wc,rc,slot==6'd4,pins,din,y4);
    wire [287:0] y5;
    fx_fifo #(1,32,32,64,0,2,1,"LUTRAM") u5(wc,rc,slot==6'd5,pins,din,y5);
    wire [287:0] y6;
    fx_fifo #(1,32,32,64,1,2,1,"LUTRAM") u6(wc,rc,slot==6'd6,pins,din,y6);
    wire [287:0] y7;
    fx_fifo #(0,32,32,64,0,2,1,"BRAM") u7(wc,rc,slot==6'd7,pins,din,y7);
    wire [287:0] y8;
    fx_fifo #(0,32,32,64,1,2,1,"BRAM") u8(wc,rc,slot==6'd8,pins,din,y8);
    wire [287:0] y9;
    fx_fifo #(0,32,32,32,1,2,1,"LUTRAM") u9(wc,rc,slot==6'd9,pins,din,y9);
    wire [287:0] y10;
    fx_fifo #(1,16,32,32,0,2,1,"BRAM") u10(wc,rc,slot==6'd10,pins,din,y10);
    wire [287:0] y11;
    fx_fifo #(1,16,32,32,1,2,1,"BRAM") u11(wc,rc,slot==6'd11,pins,din,y11);
    wire [287:0] y12;
    fx_fifo #(1,32,16,16,0,2,1,"BRAM") u12(wc,rc,slot==6'd12,pins,din,y12);
    wire [287:0] y13;
    fx_fifo #(1,32,16,16,1,2,1,"BRAM") u13(wc,rc,slot==6'd13,pins,din,y13);
    wire [287:0] y14;
    fx_fifo #(1,16,64,64,0,2,1,"BRAM") u14(wc,rc,slot==6'd14,pins,din,y14);
    wire [287:0] y15;
    fx_fifo #(1,16,64,64,1,2,0,"BRAM") u15(wc,rc,slot==6'd15,pins,din,y15);
    wire [287:0] y16;
    fx_fifo #(1,64,16,16,0,2,1,"BRAM") u16(wc,rc,slot==6'd16,pins,din,y16);
    wire [287:0] y17;
    fx_fifo #(1,64,16,16,1,2,0,"BRAM") u17(wc,rc,slot==6'd17,pins,din,y17);
    wire [287:0] y18;
    fx_fifo #(1,32,256,128,0,2,1,"BRAM") u18(wc,rc,slot==6'd18,pins,din,y18);
    wire [287:0] y19;
    fx_fifo #(1,32,256,128,1,2,1,"BRAM") u19(wc,rc,slot==6'd19,pins,din,y19);
    wire [287:0] y20;
    fx_fifo #(1,32,256,128,1,2,0,"BRAM") u20(wc,rc,slot==6'd20,pins,din,y20);
    wire [287:0] y21;
    fx_fifo #(1,256,32,16,0,2,1,"BRAM") u21(wc,rc,slot==6'd21,pins,din,y21);
    wire [287:0] y22;
    fx_fifo #(1,256,32,16,1,2,1,"BRAM") u22(wc,rc,slot==6'd22,pins,din,y22);
    wire [287:0] y23;
    fx_fifo #(1,256,32,16,1,2,0,"BRAM") u23(wc,rc,slot==6'd23,pins,din,y23);
    wire [287:0] y24;
    fx_fifo #(0,32,256,128,1,2,1,"BRAM") u24(wc,rc,slot==6'd24,pins,din,y24);
    wire [287:0] y25;
    fx_fifo #(0,256,32,16,1,2,1,"BRAM") u25(wc,rc,slot==6'd25,pins,din,y25);
    wire [287:0] y26;
    fx_axis #(1,32,4,32,2,0,"BRAM") u26(wc,rc,slot==6'd26,pins,din,y26);
    wire [287:0] y27;
    fx_axis #(0,32,4,16,2,0,"LUTRAM") u27(wc,rc,slot==6'd27,pins,din,y27);
    wire [287:0] y28;
    fx_fifo #(0,16,16,16,0,2,1,"AUTO",0,12,4,0) u28(wc,rc,slot==6'd28,pins,din,y28);
    wire [287:0] y29;
    fx_axis #(0,16,2,4,2,0,"AUTO") u29(wc,rc,slot==6'd29,pins,din,y29);
    wire [287:0] y30;
    fx_axis #(0,16,2,4,3,0,"AUTO") u30(wc,rc,slot==6'd30,pins,din,y30);
    wire [287:0] y31;
    fx_axis #(0,16,2,4,2,1,"AUTO") u31(wc,rc,slot==6'd31,pins,din,y31);
    wire [287:0] y32;
    fx_axis #(0,16,2,4,3,1,"AUTO") u32(wc,rc,slot==6'd32,pins,din,y32);
    wire [287:0] y33;
    fx_axis #(1,16,2,4,2,0,"AUTO") u33(wc,rc,slot==6'd33,pins,din,y33);
    wire [287:0] y34;
    fx_axis #(1,16,2,4,3,0,"AUTO") u34(wc,rc,slot==6'd34,pins,din,y34);
    wire [287:0] y35;
    fx_axis #(1,16,2,4,2,1,"AUTO") u35(wc,rc,slot==6'd35,pins,din,y35);
    wire [287:0] y36;
    fx_axis #(1,16,2,4,3,1,"AUTO") u36(wc,rc,slot==6'd36,pins,din,y36);
    assign response = y0 |
                      y1 |
                      y2 |
                      y3 |
                      y4 |
                      y5 |
                      y6 |
                      y7 |
                      y8 |
                      y9 |
                      y10 |
                      y11 |
                      y12 |
                      y13 |
                      y14 |
                      y15 |
                      y16 |
                      y17 |
                      y18 |
                      y19 |
                      y20 |
                      y21 |
                      y22 |
                      y23 |
                      y24 |
                      y25 |
                      y26 |
                      y27 |
                      y28 |
                      y29 |
                      y30 |
                      y31 |
                      y32 |
                      y33 |
                      y34 |
                      y35 |
                      y36;
endmodule
module fx_bank2(input wire wc,rc, input wire [5:0] slot,
 input wire [3:0] pins, input wire [255:0] din, output wire [287:0] response);
    wire [287:0] y0;
    fx_fifo #(1,32,32,64,1,2,1,"BRAM",0,48,8) u0(wc,rc,slot==6'd0,pins,din,y0);
    wire [287:0] y1;
    fx_fifo #(1,32,32,64,1,2,1,"BRAM",1,48,8) u1(wc,rc,slot==6'd1,pins,din,y1);
    wire [287:0] y2;
    fx_fifo #(1,32,32,128,1,2,1,"BRAM",0,96,16) u2(wc,rc,slot==6'd2,pins,din,y2);
    wire [287:0] y3;
    fx_fifo #(1,32,32,128,1,2,1,"BRAM",1,96,16) u3(wc,rc,slot==6'd3,pins,din,y3);
    wire [287:0] y4;
    fx_fifo #(1,32,32,16,1,2,1,"BRAM",0,12,2) u4(wc,rc,slot==6'd4,pins,din,y4);
    wire [287:0] y5;
    fx_fifo #(1,32,32,16,1,2,1,"BRAM",1,12,2) u5(wc,rc,slot==6'd5,pins,din,y5);
    wire [287:0] y6;
    fx_fifo #(1,32,32,32,1,2,1,"BRAM",0,24,4) u6(wc,rc,slot==6'd6,pins,din,y6);
    wire [287:0] y7;
    fx_fifo #(1,32,32,32,1,2,1,"BRAM",1,24,4) u7(wc,rc,slot==6'd7,pins,din,y7);
    wire [287:0] y8;
    fx_fifo #(1,32,32,64,0,2,1,"AUTO",0,48,8) u8(wc,rc,slot==6'd8,pins,din,y8);
    wire [287:0] y9;
    fx_fifo #(1,32,32,64,0,2,1,"AUTO",1,48,8) u9(wc,rc,slot==6'd9,pins,din,y9);
    wire [287:0] y10;
    fx_fifo #(1,32,32,32,1,2,1,"AUTO",0,24,4) u10(wc,rc,slot==6'd10,pins,din,y10);
    wire [287:0] y11;
    fx_fifo #(1,32,32,32,1,2,1,"AUTO",1,24,4) u11(wc,rc,slot==6'd11,pins,din,y11);
    wire [287:0] y12;
    fx_fifo #(1,32,32,32,0,2,1,"AUTO",0,24,4) u12(wc,rc,slot==6'd12,pins,din,y12);
    wire [287:0] y13;
    fx_fifo #(1,32,32,32,0,2,1,"AUTO",1,24,4) u13(wc,rc,slot==6'd13,pins,din,y13);
    wire [287:0] y14;
    fx_fifo #(1,32,256,256,1,2,1,"AUTO",0,192,8) u14(wc,rc,slot==6'd14,pins,din,y14);
    wire [287:0] y15;
    fx_fifo #(1,32,256,256,1,2,1,"AUTO",1,192,8) u15(wc,rc,slot==6'd15,pins,din,y15);
    wire [287:0] y16;
    fx_fifo #(1,32,256,256,0,2,1,"AUTO",0,192,8) u16(wc,rc,slot==6'd16,pins,din,y16);
    wire [287:0] y17;
    fx_fifo #(1,32,256,256,0,2,1,"AUTO",1,192,8) u17(wc,rc,slot==6'd17,pins,din,y17);
    wire [287:0] y18;
    fx_fifo #(1,256,32,32,1,2,1,"AUTO",0,24,8) u18(wc,rc,slot==6'd18,pins,din,y18);
    wire [287:0] y19;
    fx_fifo #(1,256,32,32,1,2,1,"AUTO",1,24,8) u19(wc,rc,slot==6'd19,pins,din,y19);
    wire [287:0] y20;
    fx_fifo #(1,256,32,32,0,2,1,"AUTO",0,24,8) u20(wc,rc,slot==6'd20,pins,din,y20);
    wire [287:0] y21;
    fx_fifo #(1,256,32,32,0,2,1,"AUTO",1,24,8) u21(wc,rc,slot==6'd21,pins,din,y21);
    wire [287:0] y22;
    fx_fifo #(0,32,32,32,1,2,1,"AUTO",0,24,4) u22(wc,rc,slot==6'd22,pins,din,y22);
    wire [287:0] y23;
    fx_fifo #(0,32,32,32,1,2,1,"AUTO",1,24,4) u23(wc,rc,slot==6'd23,pins,din,y23);
    wire [287:0] y24;
    fx_fifo #(0,32,32,32,0,2,1,"AUTO",0,24,4) u24(wc,rc,slot==6'd24,pins,din,y24);
    wire [287:0] y25;
    fx_fifo #(0,32,32,32,0,2,1,"AUTO",1,24,4) u25(wc,rc,slot==6'd25,pins,din,y25);
    assign response = y0 |
                      y1 |
                      y2 |
                      y3 |
                      y4 |
                      y5 |
                      y6 |
                      y7 |
                      y8 |
                      y9 |
                      y10 |
                      y11 |
                      y12 |
                      y13 |
                      y14 |
                      y15 |
                      y16 |
                      y17 |
                      y18 |
                      y19 |
                      y20 |
                      y21 |
                      y22 |
                      y23 |
                      y24 |
                      y25;
endmodule
