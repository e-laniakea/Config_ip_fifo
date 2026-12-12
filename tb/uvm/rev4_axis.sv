`timescale 1ns/1ps
interface rev4_if;
    logic [16:0] stim='0;
    logic wc=0,rc=0;
    wire [41:0] result;
    int slot;
endinterface

package rev4_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    class event_item extends uvm_sequence_item;
        `uvm_object_utils(event_item)
        bit [16:0] pins;
        logic [41:0] pre_obs, post_obs;
        string scenario;
        function new(string name="event_item");super.new(name);endfunction
    endclass

    class rev4_driver extends uvm_driver #(event_item);
        `uvm_component_utils(rev4_driver)
        virtual rev4_if vif;
        uvm_analysis_port #(event_item) observed;
        function new(string name,uvm_component parent);
            super.new(name,parent);observed=new("observed",this);
        endfunction
        task run_phase(uvm_phase phase);
            event_item tr;
            forever begin
                seq_item_port.get_next_item(tr);
                vif.stim=tr.pins;
                #3; tr.pre_obs=vif.result;
                #2; {vif.rc,vif.wc}=tr.pins[1:0];
                #3; tr.post_obs=vif.result;
                #2; {vif.rc,vif.wc}=0;
                observed.write(tr);
                seq_item_port.item_done();
            end
        endtask
    endclass

    // Queue prediction is independent of either RAM implementation. It uses
    // accepted handshakes and the contract for an already presented output.
    class rev4_sb extends uvm_scoreboard;
        `uvm_component_utils(rev4_sb)
        uvm_analysis_imp #(event_item,rev4_sb) actual;
        bit [10:0] pending[$];
        logic [20:0] prev='0;
        int slot, fd, samples, pushed, popped, flushed, retained;
        function new(string name,uvm_component parent);
            super.new(name,parent);actual=new("actual",this);
        endfunction
        function void check_view(logic [41:0] obs,string point);
            logic [20:0] v;
            v=obs[20:0];
            if($isunknown(obs) || obs[41:21]!==v)
                `uvm_fatal("RAM_DIFF",$sformatf("step=%0d %s BRAM=%h LUTRAM=%h",samples,point,obs[41:21],v))
            if(v[2]!=(v[6:4]==0) || v[3]!=(v[9:7]>=3) || v[9:7]>4 || v[6:4]>6)
                `uvm_fatal("STATUS",$sformatf("step=%0d %s out=%h",samples,point,v))
            if(v[0] && (!pending.size() || v[20:10]!==pending[0]))
                `uvm_fatal("QUEUE",$sformatf("step=%0d %s out=%h pending=%0d",samples,point,v,pending.size()))
        endfunction
        function void write(event_item tr);
            bit [10:0] tmp;
            bit pop,push;
            logic [20:0] v;
            v=tr.pre_obs[20:0];
            if(!tr.pins[3] || !tr.pins[2]) begin
                if(tr.pins[3] && prev[0]) begin
                    retained++;
                    flushed+=pending.size()-1;
                    tmp=pending[0];
                    pending.delete();pending.push_back(tmp);
                    if(!v[0] || v[6:4]!==3'd1 || v[2]!==0)
                        `uvm_fatal("HP_RETAIN",$sformatf("step=%0d count=%0d pe=%b",samples,v[6:4],v[2]))
                end else begin
                    flushed+=pending.size();pending.delete();
                    if(v[0]) `uvm_fatal("RESET","spurious M VALID")
                end
                if(v[1]) `uvm_fatal("RESET","S READY during reset")
            end
            check_view(tr.pre_obs,"pre");
            pop=tr.pins[(slot&4)?1:0] && tr.pins[5] && v[0];
            push=tr.pins[0] && tr.pins[4] && v[1];
            if(pop) begin tmp=pending.pop_front();popped++;end
            if(push) begin pending.push_back(tr.pins[16:6]);pushed++;end
            if(v[0] && !pop && (!tr.post_obs[0] || tr.post_obs[20:10]!==v[20:10]))
                `uvm_fatal("STALL","held beat changed")
            check_view(tr.post_obs,"post");
            prev=tr.post_obs[20:0];
            samples++;
            $fdisplay(fd,"%0d,%s,%05h,%06h,%06h,%06h,%06h,%0d,%0d,%0d",samples,tr.scenario,tr.pins,
                 tr.pre_obs[20:0],tr.pre_obs[41:21],tr.post_obs[20:0],tr.post_obs[41:21],push,pop,pending.size());
        endfunction
    endclass

    class rev4_seq extends uvm_sequence #(event_item);
        `uvm_object_utils(rev4_seq)
        bit [20:0] obs,pre;
        string label;
        function new(string name="rev4_seq");super.new(name);endfunction
        task tick(input bit [1:0] clocks=3,input bit [1:0] resets=3,
                  input bit valid=0,input bit ready=0,input bit [10:0] data=0);
            event_item tr;
            tr=event_item::type_id::create("tr");
            start_item(tr);
            tr.scenario=label;tr.pins={data,ready,valid,resets,clocks};
            finish_item(tr);
            obs=tr.post_obs[20:0];pre=tr.pre_obs[20:0];
        endtask
        task start_clean;
            repeat(4) tick(3,0);
            repeat(5) tick();
            if(!obs[1] || obs[0] || obs[9:4]!=0)
                `uvm_fatal("INIT","unexpected status after reset")
        endtask
        task push_word(input bit [10:0] value);
            int wait_cycles;
            do begin
                tick(3,3,1,0,value);
                if(++wait_cycles>18) `uvm_fatal("READY","timeout")
            end while(!pre[1]);
        endtask
        task first_presented;
            int wait_cycles;
            push_word(11'h7a5);
            while(!obs[0]) begin
                tick();
                if(++wait_cycles>18) `uvm_fatal("VALID","timeout")
            end
            if(obs[6:4]!=1 || obs[2])
                `uvm_fatal("HEAD","first presented word count")
        endtask
        task drain;
            repeat(15) tick(3,3,0,1);
            if(obs[0] || obs[9:4]!=0 || !obs[2] || !obs[1])
                `uvm_fatal("DRAIN","residual status")
        endtask
        task body();
            int n,k;
            bit [1:0] clocks;
            label="first_pulse";
            start_clean();
            first_presented();
            tick(0,2);                 // S-only assertion, no intervening clock
            tick(0,3);                 // release before next M sampling edge
            if(obs[6:4]!=1 || !obs[0]) `uvm_fatal("RELEASE","held count vanished")
            tick();
            drain();
            label="handshake_in_reset";
            start_clean();first_presented();
            tick(0,2);tick(3,2,0,1);
            repeat(4) tick(3,2,0,1);
            drain();
            label="flush_pending";
            start_clean();
            push_word(11'h55e);
            tick();
            tick(0,2);tick(0,3);
            drain();
            label="full_retain";
            start_clean();
            for(n=0;n<6;n++) push_word(11'h700+n);
            repeat(8) tick();
            if(obs[9:7]!=4 || obs[6:4]!=6 || obs[1] || !obs[0])
                `uvm_fatal("CAP","depth+2 not reached")
            tick(0,2);tick(0,3);
            repeat(6) tick();
            for(n=0;n<5;n++) push_word(11'h500+n);
            drain();
            label="m_only";
            start_clean();first_presented();
            tick(0,1);tick(0,3);
            drain();
            label="joint";
            start_clean();first_presented();
            tick(0,0);tick(0,3);drain();
            label="packed_stalls";
            start_clean();
            n=0;k=0;
            while(n<48) begin
                case(k%7)
                    0,5: clocks=1;
                    1,2: clocks=2;
                    default: clocks=3;
                endcase
                tick(clocks,3,1,k%11>=3,(n*137+11'h0a5)&11'h7ff);
                if(clocks[0] && pre[1]) n++;
                if(++k>320) `uvm_fatal("TRAFFIC","timeout")
            end
            drain();
        endtask
    endclass

    class rev4_test extends uvm_test;
        `uvm_component_utils(rev4_test)
        rev4_driver drv;
        rev4_sb sb;
        uvm_sequencer #(event_item) seqr;
        function new(string name,uvm_component parent);super.new(name,parent);endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            drv=rev4_driver::type_id::create("driver",this);
            sb=rev4_sb::type_id::create("scoreboard",this);
            seqr=new("seqr",this);
            if(!uvm_config_db#(virtual rev4_if)::get(this,"","vif",drv.vif))
                `uvm_fatal("CFG","missing interface")
        endfunction
        function void connect_phase(uvm_phase phase);
            drv.seq_item_port.connect(seqr.seq_item_export);
            drv.observed.connect(sb.actual);
        endfunction
        task run_phase(uvm_phase phase);
            rev4_seq traffic;
            string path;
            phase.raise_objection(this);
            sb.slot=drv.vif.slot;
            if(!$value$plusargs("OUT=%s",path)) `uvm_fatal("OUT","missing +OUT")
            sb.fd=$fopen(path,"w");
            if(!sb.fd) `uvm_fatal("OUT","cannot write trace")
            $fdisplay(sb.fd,"step,scenario,pins,lut_pre,bram_pre,lut_post,bram_post,push,pop,queue");
            traffic=rev4_seq::type_id::create("traffic");
            traffic.start(seqr);
            $fclose(sb.fd);
            if(sb.pending.size() || sb.pushed!=sb.popped+sb.flushed || sb.retained<3 || sb.popped<50)
                `uvm_fatal("END","incomplete queue, reset or traffic coverage")
            `uvm_info("REV4_PASS",$sformatf("slot=%0d steps=%0d accepted=%0d delivered=%0d flushed=%0d held_checks=%0d",sb.slot,sb.samples,sb.pushed,sb.popped,sb.flushed,sb.retained),UVM_LOW)
            phase.drop_objection(this);
        endtask
    endclass
endpackage

module rev4_tb #(parameter integer SLOT=0);
    import uvm_pkg::*;
    import rev4_pkg::*;
    rev4_if vif();
    fifo_rev4_pair #(.SLOT(SLOT)) pair(vif.wc,vif.rc,vif.stim,vif.result);
    initial begin
        vif.slot=SLOT;
        uvm_config_db#(virtual rev4_if)::set(null,"*","vif",vif);
        run_test("rev4_test");
    end
    initial #100000 uvm_report_fatal("TIMEOUT","UVM clock sequence timed out");
endmodule
