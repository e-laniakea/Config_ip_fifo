`timescale 1ns/1ps
module compare;
    wire [111:0] done;
    for(genvar j=0;j<112;j=j+1)begin: sample
        fifo_case #(.ID(j)) orig(done[j]);
        wire [31:0] status;
        integer nt=0;
        if(j&8)begin: a
            dual_pair #(.ID(j)) dut(orig.wc,orig.rc,orig.rst_n,status);
        end else begin: s
            matrix_pair #(.ID(j)) dut(orig.wc,orig.rst_n,status);
        end
        initial begin
            #23000;
            if(!done[j] || status[31:28]!==4'hb || status[27:18]!==nt[9:0] ||
               status[17:9]!==orig.nw || status[8:0]!==orig.nr)
                $fatal(1,"END ID=%0d word=%h ticks=%0d",j,status,nt);
            $display("MATCH %0d %08x",j,status);
        end
        if(j&8)begin
            always @(posedge orig.wc) if(orig.rst_n && !orig.wb && !done[j])begin
                if({orig.we,orig.din}!=={a.dut.we,a.dut.din})
                    $fatal(1,"write stimulus ID=%d tick=%d",j,orig.wi);
                #2;
                if({orig.wcnt,orig.ack,orig.ov,orig.full,orig.af,orig.pf,orig.hwcnt,orig.haf,orig.hpf} !==
                   {a.dut.wcnt,a.dut.ack,a.dut.ov,a.dut.full,a.dut.af,a.dut.pf,a.dut.hwcnt,a.dut.haf,a.dut.hpf})
                    $fatal(1,"write flags ID=%d tick=%d",j,orig.wi);
            end
            always @(posedge orig.rc) if(orig.rst_n && !orig.rb && !done[j])begin
                nt=nt+1;
                if(orig.re!==a.dut.re)$fatal(1,"read stimulus ID=%d tick=%d",j,nt);
                #2;
                if({orig.rcnt,orig.uf,orig.valid,orig.empty,orig.ae,orig.pe,orig.hrcnt,orig.hae,orig.hpe} !==
                   {a.dut.rcnt,a.dut.uf,a.dut.valid,a.dut.empty,a.dut.ae,a.dut.pe,a.dut.hrcnt,a.dut.hae,a.dut.hpe} ||
                   (orig.valid && (orig.dout!==a.dut.dout || orig.hdout!==a.dut.hdout)))
                    $fatal(1,"read flags/data ID=%d tick=%d",j,nt);
            end
        end
        if(!(j&8))begin
            always @(posedge orig.wc) if(orig.rst_n && !orig.wb && !done[j])begin
                if({orig.we,orig.din}!=={s.dut.we,s.dut.din})
                    $fatal(1,"write stimulus ID=%d tick=%d",j,orig.wi);
                #2;
                if({orig.wcnt,orig.ack,orig.ov,orig.full,orig.af,orig.pf,orig.hwcnt,orig.haf,orig.hpf} !==
                   {s.dut.wcnt,s.dut.ack,s.dut.ov,s.dut.full,s.dut.af,s.dut.pf,s.dut.hwcnt,s.dut.haf,s.dut.hpf})
                    $fatal(1,"write flags ID=%d tick=%d",j,orig.wi);
            end
            always @(posedge orig.rc) if(orig.rst_n && !orig.rb && !done[j])begin
                nt=nt+1;
                if(orig.re!==s.dut.re)$fatal(1,"read stimulus ID=%d tick=%d",j,nt);
                #2;
                if({orig.rcnt,orig.uf,orig.valid,orig.empty,orig.ae,orig.pe,orig.hrcnt,orig.hae,orig.hpe} !==
                   {s.dut.rcnt,s.dut.uf,s.dut.valid,s.dut.empty,s.dut.ae,s.dut.pe,s.dut.hrcnt,s.dut.hae,s.dut.hpe} ||
                   (orig.valid && (orig.dout!==s.dut.dout || orig.hdout!==s.dut.hdout)))
                    $fatal(1,"read flags/data ID=%d tick=%d",j,nt);
            end
        end
    end
    initial begin #23001; $display("PASS 112 pairs");$finish; end
endmodule
