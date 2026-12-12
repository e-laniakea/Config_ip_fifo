`timescale 1ns/1ps
// =============================================================================
// Package : fifo_uvm_pkg
// Purpose : Layered UVM 1.2 verification environment for config_fifo:
//             - Write & Read agents (sequencer, driver, monitor)
//             - Asymmetric-capable bit-exact golden scoreboard with live
//               peak-occupancy & first-word CDC latency instrumentation
//             - Functional coverage subscriber (flags, wrap, overflow,
//               underflow, simultaneous R/W, reset recovery)
//             - All 10 cases from fifodepthcalculationmadeeasy2.pdf plus
//               flag-stress/reset, asymmetric 32<->256, and sync-mode tests
// =============================================================================
package fifo_uvm_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `uvm_analysis_imp_decl(_wr)
    `uvm_analysis_imp_decl(_rd)

    // -------------------------------------------------------------------------
    // Configuration Object
    // -------------------------------------------------------------------------
    class fifo_cfg extends uvm_object;
        `uvm_object_utils(fifo_cfg)

        int    FIFO_ASYNC        = 1;
        int    WRITE_WIDTH       = 32;
        int    READ_WIDTH        = 32;
        int    WRITE_DEPTH       = 64;
        int    READ_DEPTH        = 64;
        int    FWFT_MODE         = 0;
        int    PROG_FULL_THRESH  = 48;
        int    PROG_EMPTY_THRESH = 8;
        int    FIRST_WORD_MSB    = 1;

        real   wclk_period_ns    = 10.0;
        real   rclk_period_ns    = 10.0;
        real   rclk_phase_ns     = 0.0;

        bit    allow_overflow    = 1'b0;
        bit    allow_underflow   = 1'b0;
        string case_name         = "default";
        int    pdf_min_depth     = 0;
        string metrics_file      = "";

        function new(string name = "fifo_cfg");
            super.new(name);
        endfunction
    endclass

    // -------------------------------------------------------------------------
    // Write Transaction Item
    // -------------------------------------------------------------------------
    class fifo_wr_item extends uvm_sequence_item;
        `uvm_object_utils(fifo_wr_item)

        logic [255:0] data;
        int           pre_idle;
        bit           force_when_full; // 1: pulse wr_en even if full (overflow test)
        realtime      ts_ns;
        int           hw_wr_count;

        function new(string name = "fifo_wr_item");
            super.new(name);
            data            = '0;
            pre_idle        = 0;
            force_when_full = 1'b0;
            ts_ns           = 0.0;
            hw_wr_count     = 0;
        endfunction

        function void do_copy(uvm_object rhs);
            fifo_wr_item r;
            super.do_copy(rhs);
            if (!$cast(r, rhs)) `uvm_fatal("COPY", "fifo_wr_item cast failed")
            data            = r.data;
            pre_idle        = r.pre_idle;
            force_when_full = r.force_when_full;
            ts_ns           = r.ts_ns;
            hw_wr_count     = r.hw_wr_count;
        endfunction
    endclass

    // -------------------------------------------------------------------------
    // Read Transaction Item
    // -------------------------------------------------------------------------
    class fifo_rd_item extends uvm_sequence_item;
        `uvm_object_utils(fifo_rd_item)

        logic [255:0] data;
        int           pre_idle;
        bit           force_when_empty; // 1: pulse rd_en even if empty (underflow test)
        realtime      ts_ns;
        int           hw_rd_count;

        function new(string name = "fifo_rd_item");
            super.new(name);
            data             = '0;
            pre_idle         = 0;
            force_when_empty = 1'b0;
            ts_ns            = 0.0;
            hw_rd_count      = 0;
        endfunction

        function void do_copy(uvm_object rhs);
            fifo_rd_item r;
            super.do_copy(rhs);
            if (!$cast(r, rhs)) `uvm_fatal("COPY", "fifo_rd_item cast failed")
            data             = r.data;
            pre_idle         = r.pre_idle;
            force_when_empty = r.force_when_empty;
            ts_ns            = r.ts_ns;
            hw_rd_count      = r.hw_rd_count;
        endfunction
    endclass

    // -------------------------------------------------------------------------
    // Write Driver
    // -------------------------------------------------------------------------
    class fifo_wr_driver extends uvm_driver #(fifo_wr_item);
        `uvm_component_utils(fifo_wr_driver)
        virtual fifo_if vif;
        fifo_cfg        cfg;
        int             full_stall_cycles = 0;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("CFG", "fifo_wr_driver missing vif")
            if (!uvm_config_db#(fifo_cfg)::get(this, "", "cfg", cfg))
                `uvm_fatal("CFG", "fifo_wr_driver missing cfg")
        endfunction

        task run_phase(uvm_phase phase);
            fifo_wr_item req;
            vif.wr_en <= 1'b0;
            vif.din   <= '0;

            forever begin
                seq_item_port.get_next_item(req);

                while (!vif.wrst_n || vif.wr_rst_busy) @(posedge vif.wclk);

                if (req.pre_idle > 0) begin
                    @(negedge vif.wclk);
                    vif.wr_en <= 1'b0;
                    repeat (req.pre_idle) @(posedge vif.wclk);
                end

                if (req.force_when_full) begin
                    @(negedge vif.wclk);
                    vif.din   <= req.data;
                    vif.wr_en <= 1'b1;
                    @(posedge vif.wclk);
                    @(negedge vif.wclk);
                    vif.wr_en <= 1'b0;
                end else begin
                    // Check full at negedge (after previous posedge NBA settles)
                    @(negedge vif.wclk);
                    while (vif.full || vif.wr_rst_busy) begin
                        vif.wr_en <= 1'b0;
                        @(posedge vif.wclk);
                        if (vif.full && !vif.wr_rst_busy) full_stall_cycles++;
                        @(negedge vif.wclk);
                    end
                    vif.din   <= req.data;
                    vif.wr_en <= 1'b1;
                    @(posedge vif.wclk);
                end

                seq_item_port.item_done();
                #0;
                if (!seq_item_port.has_do_available()) begin
                    @(negedge vif.wclk);
                    vif.wr_en <= 1'b0;
                end
            end
        endtask
    endclass

    // -------------------------------------------------------------------------
    // Read Driver
    // -------------------------------------------------------------------------
    class fifo_rd_driver extends uvm_driver #(fifo_rd_item);
        `uvm_component_utils(fifo_rd_driver)
        virtual fifo_if vif;
        fifo_cfg        cfg;
        int             empty_wait_cycles = 0;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("CFG", "fifo_rd_driver missing vif")
            if (!uvm_config_db#(fifo_cfg)::get(this, "", "cfg", cfg))
                `uvm_fatal("CFG", "fifo_rd_driver missing cfg")
        endfunction

        task run_phase(uvm_phase phase);
            fifo_rd_item req;
            vif.rd_en <= 1'b0;

            forever begin
                seq_item_port.get_next_item(req);

                while (!vif.rrst_n || vif.rd_rst_busy) @(posedge vif.rclk);

                if (req.pre_idle > 0) begin
                    @(negedge vif.rclk);
                    vif.rd_en <= 1'b0;
                    repeat (req.pre_idle) @(posedge vif.rclk);
                end

                if (req.force_when_empty) begin
                    @(negedge vif.rclk);
                    vif.rd_en <= 1'b1;
                    @(posedge vif.rclk);
                    @(negedge vif.rclk);
                    vif.rd_en <= 1'b0;
                end else begin
                    // Check empty at negedge (after previous posedge NBA settles)
                    @(negedge vif.rclk);
                    while (vif.empty || vif.rd_rst_busy) begin
                        vif.rd_en <= 1'b0;
                        @(posedge vif.rclk);
                        if (vif.empty && !vif.rd_rst_busy) empty_wait_cycles++;
                        @(negedge vif.rclk);
                    end
                    vif.rd_en <= 1'b1;
                    @(posedge vif.rclk);
                end

                seq_item_port.item_done();
                #0;
                if (!seq_item_port.has_do_available()) begin
                    @(negedge vif.rclk);
                    vif.rd_en <= 1'b0;
                end
            end
        endtask
    endclass

    // -------------------------------------------------------------------------
    // Write Monitor
    // -------------------------------------------------------------------------
    class fifo_wr_monitor extends uvm_monitor;
        `uvm_component_utils(fifo_wr_monitor)
        virtual fifo_if vif;
        fifo_cfg        cfg;
        uvm_analysis_port #(fifo_wr_item) ap;

        int overflow_events = 0;
        int peak_hw_wr_cnt  = 0;

        function new(string name, uvm_component parent);
            super.new(name, parent);
            ap = new("ap", this);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("CFG", "fifo_wr_monitor missing vif")
            if (!uvm_config_db#(fifo_cfg)::get(this, "", "cfg", cfg))
                `uvm_fatal("CFG", "fifo_wr_monitor missing cfg")
        endfunction

        task run_phase(uvm_phase phase);
            forever begin
                @(posedge vif.wclk);
                if (!vif.wrst_n || vif.wr_rst_busy) continue;
                if (int'(vif.wr_data_count) > peak_hw_wr_cnt)
                    peak_hw_wr_cnt = int'(vif.wr_data_count);
                if (vif.overflow) begin
                    overflow_events++;
                    if (!cfg.allow_overflow)
                        `uvm_error("WR_MON", "Unexpected FIFO overflow pulse detected!")
                end
                if (vif.wr_en && !vif.full && !vif.wr_rst_busy) begin
                    fifo_wr_item t = fifo_wr_item::type_id::create("wr_mon_t");
                    t.data        = vif.din;
                    t.ts_ns       = $realtime;
                    t.hw_wr_count = int'(vif.wr_data_count);
                    ap.write(t);
                end
            end
        endtask
    endclass

    // -------------------------------------------------------------------------
    // Read Monitor (supports both FWFT_MODE=1 and Standard FWFT_MODE=0)
    // -------------------------------------------------------------------------
    class fifo_rd_monitor extends uvm_monitor;
        `uvm_component_utils(fifo_rd_monitor)
        virtual fifo_if vif;
        fifo_cfg        cfg;
        uvm_analysis_port #(fifo_rd_item) ap;

        int underflow_events = 0;
        int peak_hw_rd_cnt   = 0;

        function new(string name, uvm_component parent);
            super.new(name, parent);
            ap = new("ap", this);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("CFG", "fifo_rd_monitor missing vif")
            if (!uvm_config_db#(fifo_cfg)::get(this, "", "cfg", cfg))
                `uvm_fatal("CFG", "fifo_rd_monitor missing cfg")
        endfunction

        task run_phase(uvm_phase phase);
            forever begin
                @(posedge vif.rclk);
                if (!vif.rrst_n || vif.rd_rst_busy) continue;
                if (int'(vif.rd_data_count) > peak_hw_rd_cnt)
                    peak_hw_rd_cnt = int'(vif.rd_data_count);
                if (vif.underflow) begin
                    underflow_events++;
                    if (!cfg.allow_underflow)
                        `uvm_error("RD_MON", "Unexpected FIFO underflow pulse detected!")
                end
                if (cfg.FWFT_MODE != 0) begin
                    if (vif.rd_en && !vif.empty && !vif.rd_rst_busy) begin
                        fifo_rd_item t = fifo_rd_item::type_id::create("rd_mon_t");
                        t.data        = vif.dout;
                        t.ts_ns       = $realtime;
                        t.hw_rd_count = int'(vif.rd_data_count);
                        ap.write(t);
                    end
                end else begin
                    if (vif.valid) begin
                        fifo_rd_item t = fifo_rd_item::type_id::create("rd_mon_t");
                        t.data        = vif.dout;
                        t.ts_ns       = $realtime;
                        t.hw_rd_count = int'(vif.rd_data_count);
                        ap.write(t);
                    end
                end
            end
        endtask
    endclass

    // -------------------------------------------------------------------------
    // Write & Read Agents
    // -------------------------------------------------------------------------
    class fifo_wr_agent extends uvm_agent;
        `uvm_component_utils(fifo_wr_agent)
        uvm_sequencer #(fifo_wr_item) sqr;
        fifo_wr_driver                drv;
        fifo_wr_monitor               mon;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            sqr = uvm_sequencer#(fifo_wr_item)::type_id::create("sqr", this);
            drv = fifo_wr_driver::type_id::create("drv", this);
            mon = fifo_wr_monitor::type_id::create("mon", this);
        endfunction

        function void connect_phase(uvm_phase phase);
            super.connect_phase(phase);
            drv.seq_item_port.connect(sqr.seq_item_export);
        endfunction
    endclass

    class fifo_rd_agent extends uvm_agent;
        `uvm_component_utils(fifo_rd_agent)
        uvm_sequencer #(fifo_rd_item) sqr;
        fifo_rd_driver                drv;
        fifo_rd_monitor               mon;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            sqr = uvm_sequencer#(fifo_rd_item)::type_id::create("sqr", this);
            drv = fifo_rd_driver::type_id::create("drv", this);
            mon = fifo_rd_monitor::type_id::create("mon", this);
        endfunction

        function void connect_phase(uvm_phase phase);
            super.connect_phase(phase);
            drv.seq_item_port.connect(sqr.seq_item_export);
        endfunction
    endclass

    // -------------------------------------------------------------------------
    // Bit-Accurate Asymmetric-Capable Golden Scoreboard
    // -------------------------------------------------------------------------
    class fifo_scoreboard extends uvm_scoreboard;
        `uvm_component_utils(fifo_scoreboard)
        uvm_analysis_imp_wr #(fifo_wr_item, fifo_scoreboard) imp_wr;
        uvm_analysis_imp_rd #(fifo_rd_item, fifo_scoreboard) imp_rd;
        uvm_analysis_port #(fifo_rd_item) verified_ap;
        fifo_cfg cfg;

        // Narrow-lane FIFO queue for exact symmetric & asymmetric comparison
        logic [255:0] lane_q[$];
        int           lane_w;
        int           wr_lanes;
        int           rd_lanes;

        int           wr_words       = 0;
        int           rd_words       = 0;
        int           live_wr_occ    = 0;
        int           peak_live_occ  = 0;
        realtime      first_wr_ns    = -1.0;
        realtime      last_wr_ns     = 0.0;
        realtime      first_rd_ns    = -1.0;
        realtime      last_rd_ns     = 0.0;

        function new(string name, uvm_component parent);
            super.new(name, parent);
            imp_wr = new("imp_wr", this);
            imp_rd = new("imp_rd", this);
            verified_ap = new("verified_ap", this);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(fifo_cfg)::get(this, "", "cfg", cfg))
                `uvm_fatal("CFG", "fifo_scoreboard missing cfg")
            lane_w   = (cfg.WRITE_WIDTH <= cfg.READ_WIDTH) ? cfg.WRITE_WIDTH : cfg.READ_WIDTH;
            wr_lanes = cfg.WRITE_WIDTH / lane_w;
            rd_lanes = cfg.READ_WIDTH  / lane_w;
        endfunction

        function void clear_queue();
            lane_q.delete();
            live_wr_occ = 0;
        endfunction

        function void write_wr(fifo_wr_item t);
            logic [255:0] lane_val;
            if (first_wr_ns < 0.0) first_wr_ns = t.ts_ns;
            last_wr_ns = t.ts_ns;
            for (int l = 0; l < wr_lanes; l++) begin
                lane_val = '0;
                for (int b = 0; b < lane_w; b++) begin
                    if (cfg.FIRST_WORD_MSB != 0)
                        lane_val[b] = t.data[cfg.WRITE_WIDTH - 1 - l*lane_w - (lane_w - 1 - b)];
                    else
                        lane_val[b] = t.data[l*lane_w + b];
                end
                lane_q.push_back(lane_val);
            end
            wr_words++;
            live_wr_occ = (lane_q.size() + wr_lanes - 1) / wr_lanes;
            if (live_wr_occ > peak_live_occ) peak_live_occ = live_wr_occ;
        endfunction

        function void write_rd(fifo_rd_item t);
            logic [255:0] exp_word = '0;
            logic [255:0] act_word = '0;
            logic [255:0] lane_val;

            if (first_rd_ns < 0.0) first_rd_ns = t.ts_ns;
            last_rd_ns = t.ts_ns;

            if (lane_q.size() < rd_lanes) begin
                `uvm_error("SB", $sformatf("Read underflow in scoreboard: need %0d lanes, have %0d", rd_lanes, lane_q.size()))
                return;
            end

            for (int l = 0; l < rd_lanes; l++) begin
                lane_val = lane_q.pop_front();
                for (int b = 0; b < lane_w; b++) begin
                    if (cfg.FIRST_WORD_MSB != 0)
                        exp_word[cfg.READ_WIDTH - 1 - l*lane_w - (lane_w - 1 - b)] = lane_val[b];
                    else
                        exp_word[l*lane_w + b] = lane_val[b];
                end
            end

            for (int b = 0; b < cfg.READ_WIDTH; b++) act_word[b] = t.data[b];

            if (act_word !== exp_word) begin
                `uvm_error("SB", $sformatf("Data mismatch at read word %0d: got 0x%0h expected 0x%0h", rd_words, act_word, exp_word))
            end else begin
                verified_ap.write(t);
            end

            rd_words++;
            live_wr_occ = (lane_q.size() + wr_lanes - 1) / wr_lanes;
        endfunction

        function void report_phase(uvm_phase phase);
            real first_lat_ns = (first_rd_ns >= 0.0 && first_wr_ns >= 0.0) ? (first_rd_ns - first_wr_ns) : 0.0;
            real burst_dur_ns = (last_rd_ns >= first_wr_ns && first_wr_ns >= 0.0) ? (last_rd_ns - first_wr_ns) : 0.0;
            super.report_phase(phase);
            if (lane_q.size() != 0)
                `uvm_error("SB", $sformatf("%0d unread lanes left in scoreboard at end of test", lane_q.size()))
            if (rd_words == 0)
                `uvm_error("SB", "Zero read words verified!")

            `uvm_info("SB_SUMMARY", $sformatf(
                "Case=%s | WR=%0d RD=%0d | PDF_Min=%0d | PeakLiveOcc=%0d (Depth=%0d) | FirstLat=%0.2f ns | BurstDur=%0.2f ns",
                cfg.case_name, wr_words, rd_words, cfg.pdf_min_depth, peak_live_occ, cfg.WRITE_DEPTH,
                first_lat_ns, burst_dur_ns), UVM_LOW)

        endfunction

        // Called by the test after all end-of-test checks have passed.
        function void save_metrics();
            real first_lat_ns = first_rd_ns - first_wr_ns;
            real burst_dur_ns = last_rd_ns - first_wr_ns;
            if (cfg.metrics_file != "") begin
                int fd = $fopen(cfg.metrics_file, "a");
                if (fd) begin
                    $fdisplay(fd, "%s,Config_ip_fifo,%0d,%0d,%0d,%0.3f,%0.3f,%0d,%0d",
                              cfg.case_name, cfg.pdf_min_depth, cfg.WRITE_DEPTH, peak_live_occ,
                              first_lat_ns, burst_dur_ns, wr_words, rd_words);
                    $fclose(fd);
                end else `uvm_error("IO", $sformatf("Cannot append to %s", cfg.metrics_file))
            end
        endfunction
    endclass

    // -------------------------------------------------------------------------
    // Functional Coverage Collector
    // -------------------------------------------------------------------------
    class fifo_coverage extends uvm_component;
        `uvm_component_utils(fifo_coverage)
        virtual fifo_if vif;
        fifo_cfg        cfg;

        bit cov_full, cov_afull, cov_pfull, cov_ovf;
        bit cov_empty, cov_aempty, cov_pempty, cov_udf;
        bit cov_sim_rw, cov_rst_rec;
        bit cov_wr_wrap, cov_rd_wrap, recovery_pending;
        int wr_accepted, rd_accepted, same_time_rw;
        int wr_pos, rd_pos;
        realtime last_wr_ns = -1.0, last_rd_ns = -1.0;
        uvm_analysis_imp_rd #(fifo_rd_item, fifo_coverage) verified_imp;

        covergroup cg_wr;
            cp_full:  coverpoint cov_full  { bins lo = {0}; bins hi = {1}; }
            cp_afull: coverpoint cov_afull { bins lo = {0}; bins hi = {1}; }
            cp_pfull: coverpoint cov_pfull { bins lo = {0}; bins hi = {1}; }
            cp_ovf:   coverpoint cov_ovf   { bins lo = {0}; bins hi = {1}; }
        endgroup

        covergroup cg_rd;
            cp_empty:  coverpoint cov_empty  { bins lo = {0}; bins hi = {1}; }
            cp_aempty: coverpoint cov_aempty { bins lo = {0}; bins hi = {1}; }
            cp_pempty: coverpoint cov_pempty { bins lo = {0}; bins hi = {1}; }
            cp_udf:    coverpoint cov_udf    { bins lo = {0}; bins hi = {1}; }
        endgroup

        covergroup cg_events;
            cp_sim_rw:  coverpoint cov_sim_rw  { bins hit = {1}; }
            cp_rst_rec: coverpoint cov_rst_rec { bins hit = {1}; }
            cp_wr_wrap: coverpoint cov_wr_wrap { bins hit = {1}; }
            cp_rd_wrap: coverpoint cov_rd_wrap { bins hit = {1}; }
        endgroup

        function new(string name, uvm_component parent);
            super.new(name, parent);
            cg_wr     = new();
            cg_rd     = new();
            cg_events = new();
            verified_imp = new("verified_imp", this);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("CFG", "fifo_coverage missing vif")
            if (!uvm_config_db#(fifo_cfg)::get(this, "", "cfg", cfg))
                `uvm_fatal("CFG", "fifo_coverage missing cfg")
        endfunction

        // Only a matched read after a mid-stream reset proves recovery.
        function void write_rd(fifo_rd_item t);
            if (recovery_pending) begin
                recovery_pending = 1'b0;
                cov_rst_rec = 1'b1;
                cg_events.sample();
            end
        endfunction

        // Match exact timestamps after both domains have accepted a transfer.
        // Use realtime to preserve sub-ns offsets between asynchronous clocks.
        function void note_accept(bit is_write);
            if (is_write) begin
                last_wr_ns = $realtime;
                wr_accepted++;
                wr_pos++;
                if (wr_pos == cfg.WRITE_DEPTH) begin
                    wr_pos = 0;
                    cov_wr_wrap = 1'b1;
                end
            end else begin
                last_rd_ns = $realtime;
                rd_accepted++;
                rd_pos++;
                if (rd_pos == cfg.READ_DEPTH) begin
                    rd_pos = 0;
                    cov_rd_wrap = 1'b1;
                end
            end
            if (last_wr_ns == last_rd_ns) begin
                same_time_rw++;
                cov_sim_rw = 1'b1;
            end
            cg_events.sample();
        endfunction

        task run_phase(uvm_phase phase);
            fork
                forever begin
                    @(posedge vif.wclk);
                    if (!vif.wrst_n || vif.wr_rst_busy) begin
                        wr_pos = 0;
                        continue;
                    end
                    cov_full  = vif.full;
                    cov_afull = vif.almost_full;
                    cov_pfull = vif.prog_full;
                    cov_ovf   = vif.overflow;
                    cg_wr.sample();
                    if (vif.wr_en && !vif.full) note_accept(1'b1);
                end
                forever begin
                    @(posedge vif.rclk);
                    if (!vif.rrst_n || vif.rd_rst_busy) begin
                        rd_pos = 0;
                        if (rd_accepted > 0) recovery_pending = 1'b1;
                        continue;
                    end
                    cov_empty  = vif.empty;
                    cov_aempty = vif.almost_empty;
                    cov_pempty = vif.prog_empty;
                    cov_udf    = vif.underflow;
                    cg_rd.sample();
                    if (vif.rd_en && !vif.empty) note_accept(1'b0);
                end
            join
        endtask

        function void report_phase(uvm_phase phase);
            real tot = (cg_wr.get_inst_coverage() + cg_rd.get_inst_coverage() + cg_events.get_inst_coverage()) / 3.0;
            super.report_phase(phase);
            `uvm_info("COV", $sformatf("Coverage: wr=%0.2f%% rd=%0.2f%% events=%0.2f%% total=%0.2f%%",
                cg_wr.get_inst_coverage(), cg_rd.get_inst_coverage(), cg_events.get_inst_coverage(), tot), UVM_LOW)
            `uvm_info("EVENTS", $sformatf("accepted_wr=%0d accepted_rd=%0d coincident=%0d wr_wrap=%0b rd_wrap=%0b recovered=%0b",
                wr_accepted, rd_accepted, same_time_rw, cov_wr_wrap, cov_rd_wrap, cov_rst_rec), UVM_LOW)
        endfunction
    endclass

    // -------------------------------------------------------------------------
    // Environment
    // -------------------------------------------------------------------------
    class fifo_env extends uvm_env;
        `uvm_component_utils(fifo_env)
        fifo_wr_agent   wr_agt;
        fifo_rd_agent   rd_agt;
        fifo_scoreboard sb;
        fifo_coverage   cov;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            wr_agt = fifo_wr_agent::type_id::create("wr_agt", this);
            rd_agt = fifo_rd_agent::type_id::create("rd_agt", this);
            sb     = fifo_scoreboard::type_id::create("sb", this);
            cov    = fifo_coverage::type_id::create("cov", this);
        endfunction

        function void connect_phase(uvm_phase phase);
            super.connect_phase(phase);
            wr_agt.mon.ap.connect(sb.imp_wr);
            rd_agt.mon.ap.connect(sb.imp_rd);
            sb.verified_ap.connect(cov.verified_imp);
        endfunction
    endclass

    // -------------------------------------------------------------------------
    // Reusable Burst Sequences
    // -------------------------------------------------------------------------
    class fifo_wr_burst_seq extends uvm_sequence #(fifo_wr_item);
        `uvm_object_utils(fifo_wr_burst_seq)
        int num_words       = 120;
        int idle_between    = 0;
        int init_idle       = 0;
        bit force_when_full = 1'b0;
        int seed_offset     = 0;

        function new(string name = "fifo_wr_burst_seq");
            super.new(name);
        endfunction

        task body();
            for (int i = 0; i < num_words; i++) begin
                fifo_wr_item req = fifo_wr_item::type_id::create($sformatf("wr_%0d", i));
                start_item(req);
                // Deterministic multi-word pattern covering full 256-bit bus
                req.data = {
                    32'hA500_0000 | (i + seed_offset),
                    32'h5A00_0000 | ((i + seed_offset) * 3),
                    32'h3C00_0000 | ((i + seed_offset) * 5),
                    32'hC300_0000 | ((i + seed_offset) * 7),
                    32'hF000_0000 | ((i + seed_offset) * 11),
                    32'h0F00_0000 | ((i + seed_offset) * 13),
                    32'h9600_0000 | ((i + seed_offset) * 17),
                    32'h1234_0000 | (i + seed_offset)
                };
                req.pre_idle        = (i == 0) ? init_idle : idle_between;
                req.force_when_full = force_when_full;
                finish_item(req);
            end
        endtask
    endclass

    class fifo_rd_burst_seq extends uvm_sequence #(fifo_rd_item);
        `uvm_object_utils(fifo_rd_burst_seq)
        int num_words        = 120;
        int idle_between     = 0;
        int init_idle        = 0;
        bit force_when_empty = 1'b0;

        function new(string name = "fifo_rd_burst_seq");
            super.new(name);
        endfunction

        task body();
            for (int i = 0; i < num_words; i++) begin
                fifo_rd_item req = fifo_rd_item::type_id::create($sformatf("rd_%0d", i));
                start_item(req);
                req.pre_idle         = (i == 0) ? init_idle : idle_between;
                req.force_when_empty = force_when_empty;
                finish_item(req);
            end
        endtask
    endclass

    // Case 9 read sequence: 8 reads per 10 clocks (2 idle cycles, then 8 consecutive reads)
    class fifo_case9_rd_seq extends uvm_sequence #(fifo_rd_item);
        `uvm_object_utils(fifo_case9_rd_seq)
        int num_words = 160;

        function new(string name = "fifo_case9_rd_seq");
            super.new(name);
        endfunction

        task body();
            for (int i = 0; i < num_words; i++) begin
                fifo_rd_item req = fifo_rd_item::type_id::create($sformatf("c9_rd_%0d", i));
                start_item(req);
                // Worst-case 8/10 read pattern: 2 idle cycles before every block of 8 reads
                req.pre_idle         = ((i % 8) == 0) ? 2 : 0;
                req.force_when_empty = 1'b0;
                finish_item(req);
            end
        endtask
    endclass

    // -------------------------------------------------------------------------
    // Base Test
    // -------------------------------------------------------------------------
    class fifo_base_test extends uvm_test;
        `uvm_component_utils(fifo_base_test)
        fifo_env        env;
        fifo_cfg        cfg;
        virtual fifo_if vif;
        int expected_wr, expected_rd;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        virtual function void configure_case();
            // Override in derived tests
        endfunction

        function void build_phase(uvm_phase phase);
            string mf = "";
            super.build_phase(phase);
            cfg = fifo_cfg::type_id::create("cfg");
            if (!uvm_config_db#(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("CFG", "fifo_base_test missing vif")
            void'(uvm_config_db#(int)::get(this, "", "FIFO_ASYNC",        cfg.FIFO_ASYNC));
            void'(uvm_config_db#(int)::get(this, "", "WRITE_WIDTH",       cfg.WRITE_WIDTH));
            void'(uvm_config_db#(int)::get(this, "", "READ_WIDTH",        cfg.READ_WIDTH));
            void'(uvm_config_db#(int)::get(this, "", "WRITE_DEPTH",       cfg.WRITE_DEPTH));
            void'(uvm_config_db#(int)::get(this, "", "READ_DEPTH",        cfg.READ_DEPTH));
            void'(uvm_config_db#(int)::get(this, "", "FWFT_MODE",         cfg.FWFT_MODE));
            void'(uvm_config_db#(int)::get(this, "", "PROG_FULL_THRESH",  cfg.PROG_FULL_THRESH));
            void'(uvm_config_db#(int)::get(this, "", "PROG_EMPTY_THRESH", cfg.PROG_EMPTY_THRESH));
            void'(uvm_config_db#(int)::get(this, "", "FIRST_WORD_MSB",    cfg.FIRST_WORD_MSB));

            configure_case();

            if ($value$plusargs("METRICS_FILE=%s", mf)) cfg.metrics_file = mf;

            // Apply clock frequencies & assertion settings to virtual interface
            vif.wclk_period_ns = cfg.wclk_period_ns;
            vif.rclk_period_ns = cfg.rclk_period_ns;
            vif.rclk_phase_ns  = cfg.rclk_phase_ns;
            vif.fwft_mode      = (cfg.FWFT_MODE != 0);
            vif.read_width     = cfg.READ_WIDTH;
            vif.write_depth    = cfg.WRITE_DEPTH;
            vif.prog_full_thresh = cfg.PROG_FULL_THRESH;
            vif.prog_empty_thresh = cfg.PROG_EMPTY_THRESH;
            vif.clocks_configured = 1'b1;

            uvm_config_db#(fifo_cfg)::set(this, "*", "cfg", cfg);
            env = fifo_env::type_id::create("env", this);
        endfunction

        // Bottom-up report runs after both domain monitors and the scoreboard.
        function void report_phase(uvm_phase phase);
            uvm_report_server server = uvm_report_server::get_server();
            super.report_phase(phase);
            if (env.cov.wr_accepted != expected_wr || env.cov.rd_accepted != expected_rd)
                `uvm_error("TEST", $sformatf("Expected WR/RD %0d/%0d, accepted %0d/%0d",
                    expected_wr, expected_rd, env.cov.wr_accepted, env.cov.rd_accepted))
            if (env.sb.wr_words != env.cov.wr_accepted || env.sb.rd_words != env.cov.rd_accepted)
                `uvm_error("TEST", "Scoreboard counts disagree with accepted writes or reads")
            if (server.get_severity_count(UVM_ERROR) == 0 && server.get_severity_count(UVM_FATAL) == 0)
                env.sb.save_metrics();
            if (server.get_severity_count(UVM_ERROR) == 0 && server.get_severity_count(UVM_FATAL) == 0)
                `uvm_info("PASS", $sformatf("%s PASSED (WR=%0d RD=%0d stalls=%0d)", cfg.case_name,
                    env.sb.wr_words, env.sb.rd_words, env.wr_agt.drv.full_stall_cycles), UVM_LOW)
        endfunction

        task do_reset(int cycles = 6);
            vif.wrst_n <= 1'b0;
            vif.rrst_n <= 1'b0;
            vif.wr_en  <= 1'b0;
            vif.rd_en  <= 1'b0;
            repeat (cycles) @(posedge vif.wclk);
            repeat (cycles) @(posedge vif.rclk);
            @(negedge vif.wclk);
            vif.wrst_n <= 1'b1;
            vif.rrst_n <= 1'b1;
            wait (!vif.wr_rst_busy && !vif.rd_rst_busy);
            repeat (2) @(posedge vif.wclk);
            repeat (2) @(posedge vif.rclk);
        endtask

        task run_pdf_burst(int burst_len, int wr_idle, int rd_idle, int rd_init_idle = 0, bit use_case9_rd = 1'b0);
            fifo_wr_burst_seq wseq = fifo_wr_burst_seq::type_id::create("wseq");
            fifo_rd_burst_seq rseq = fifo_rd_burst_seq::type_id::create("rseq");
            fifo_case9_rd_seq c9seq = fifo_case9_rd_seq::type_id::create("c9seq");

            wseq.num_words    = burst_len;
            wseq.idle_between = wr_idle;
            rseq.num_words    = burst_len;
            rseq.idle_between = rd_idle;
            rseq.init_idle    = rd_init_idle;
            c9seq.num_words   = burst_len;
            expected_wr = burst_len;
            expected_rd = burst_len;

            fork
                wseq.start(env.wr_agt.sqr);
                begin
                    if (use_case9_rd)
                        c9seq.start(env.rd_agt.sqr);
                    else
                        rseq.start(env.rd_agt.sqr);
                end
            join

            repeat (12) @(posedge vif.rclk);
            if (env.wr_agt.drv.full_stall_cycles != 0)
                `uvm_error("DEPTH", $sformatf("%s: Unexpected full stall (%0d cycles) at WRITE_DEPTH=%0d!",
                    cfg.case_name, env.wr_agt.drv.full_stall_cycles, cfg.WRITE_DEPTH))
        endtask
    endclass

    // -------------------------------------------------------------------------
    // fifodepthcalculationmadeeasy2.pdf Cases 1..10
    // -------------------------------------------------------------------------
    // Case 1 (& Case 2): fA=80MHz > fB=50MHz, burst=120, 0 wr idle / 0 rd idle -> PDF min depth = 45
    class fifo_pdf_case1_test extends fifo_base_test;
        `uvm_component_utils(fifo_pdf_case1_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void configure_case();
            cfg.case_name      = "Case1_80to50MHz_NoIdle";
            cfg.wclk_period_ns = 12.5;
            cfg.rclk_period_ns = 20.0;
            cfg.rclk_phase_ns  = 3.0;
            cfg.pdf_min_depth  = 45;
        endfunction
        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            do_reset();
            run_pdf_burst(120, 0, 0);
            phase.drop_objection(this);
        endtask
    endclass

    // Case 3 (& Case 4): fA=80MHz > fB=50MHz, burst=120, 1 wr idle (50%) / 3 rd idle (25%) -> PDF min depth = 83
    class fifo_pdf_case3_test extends fifo_base_test;
        `uvm_component_utils(fifo_pdf_case3_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void configure_case();
            cfg.case_name      = "Case3_80to50MHz_Duty50_25";
            cfg.wclk_period_ns = 12.5;
            cfg.rclk_period_ns = 20.0;
            cfg.rclk_phase_ns  = 4.0;
            cfg.pdf_min_depth  = 83;
        endfunction
        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            do_reset();
            run_pdf_burst(120, 1, 3);
            phase.drop_objection(this);
        endtask
    endclass

    // Case 5: fA=30MHz < fB=50MHz, burst=120, 0 wr idle / 0 rd idle -> PDF min depth = 1
    class fifo_pdf_case5_test extends fifo_base_test;
        `uvm_component_utils(fifo_pdf_case5_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void configure_case();
            cfg.case_name      = "Case5_30to50MHz_NoIdle";
            cfg.wclk_period_ns = 33.333;
            cfg.rclk_period_ns = 20.0;
            cfg.rclk_phase_ns  = 5.0;
            cfg.pdf_min_depth  = 1;
        endfunction
        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            do_reset();
            run_pdf_burst(120, 0, 0);
            phase.drop_objection(this);
        endtask
    endclass

    // Case 6: fA=30MHz < fB=50MHz, burst=120, 1 wr idle / 3 rd idle -> PDF min depth = 20
    class fifo_pdf_case6_test extends fifo_base_test;
        `uvm_component_utils(fifo_pdf_case6_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void configure_case();
            cfg.case_name      = "Case6_30to50MHz_Idle1_3";
            cfg.wclk_period_ns = 33.333;
            cfg.rclk_period_ns = 20.0;
            cfg.rclk_phase_ns  = 2.5;
            cfg.pdf_min_depth  = 20;
        endfunction
        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            do_reset();
            run_pdf_burst(120, 1, 3);
            phase.drop_objection(this);
        endtask
    endclass

    // Case 7: fA=fB=30MHz (phase shifted), burst=120, 0 idle -> PDF min depth = 1
    class fifo_pdf_case7_test extends fifo_base_test;
        `uvm_component_utils(fifo_pdf_case7_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void configure_case();
            cfg.case_name      = "Case7_30to30MHz_PhaseShift";
            cfg.wclk_period_ns = 33.333;
            cfg.rclk_period_ns = 33.333;
            cfg.rclk_phase_ns  = 11.7;
            cfg.pdf_min_depth  = 1;
        endfunction
        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            do_reset();
            run_pdf_burst(120, 0, 0);
            phase.drop_objection(this);
        endtask
    endclass

    // Case 8: fA=fB=50MHz, burst=120, 1 wr idle / 3 rd idle -> PDF min depth = 60
    class fifo_pdf_case8_test extends fifo_base_test;
        `uvm_component_utils(fifo_pdf_case8_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void configure_case();
            cfg.case_name      = "Case8_50to50MHz_Idle1_3";
            cfg.wclk_period_ns = 20.0;
            cfg.rclk_period_ns = 20.0;
            cfg.rclk_phase_ns  = 6.3;
            cfg.pdf_min_depth  = 60;
        endfunction
        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            do_reset();
            run_pdf_burst(120, 1, 3);
            phase.drop_objection(this);
        endtask
    endclass

    // Case 9: Worst-case back-to-back burst 160 writes (80/100 + 80/100) vs 8/10 reads -> PDF min depth = 32
    class fifo_pdf_case9_test extends fifo_base_test;
        `uvm_component_utils(fifo_pdf_case9_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void configure_case();
            cfg.case_name      = "Case9_100MHz_Burst160_8of10";
            cfg.wclk_period_ns = 10.0;
            cfg.rclk_period_ns = 10.0;
            cfg.rclk_phase_ns  = 3.7;
            cfg.pdf_min_depth  = 32;
        endfunction
        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            do_reset();
            run_pdf_burst(160, 0, 0, 0, 1'b1);
            phase.drop_objection(this);
        endtask
    endclass

    // Case 10: fA=25MHz = fB/4 (fB=100MHz), 100 writes over 4000ns, read active 25% (after 3000ns idle) -> PDF min depth = 75
    class fifo_pdf_case10_test extends fifo_base_test;
        `uvm_component_utils(fifo_pdf_case10_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void configure_case();
            cfg.case_name      = "Case10_25to100MHz_25pctWin";
            cfg.wclk_period_ns = 40.0;
            cfg.rclk_period_ns = 10.0;
            cfg.rclk_phase_ns  = 2.1;
            cfg.pdf_min_depth  = 75;
        endfunction
        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            do_reset();
            // 3000ns @ 100MHz = 300 rclk cycles idle, then 100 continuous reads over 1000ns
            run_pdf_burst(100, 0, 0, 300, 1'b0);
            phase.drop_objection(this);
        endtask
    endclass

    // -------------------------------------------------------------------------
    // Full Flag Stress, Overflow/Underflow, Wrap-around & Reset Recovery Test
    // -------------------------------------------------------------------------
    class fifo_stress_flags_test extends fifo_base_test;
        `uvm_component_utils(fifo_stress_flags_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void configure_case();
            cfg.case_name       = "Stress_Flags_Ovf_Udf_Reset";
            cfg.wclk_period_ns  = 10.0;
            cfg.rclk_period_ns  = 14.3;
            cfg.rclk_phase_ns   = 2.7;
            cfg.allow_overflow  = 1'b1;
            cfg.allow_underflow = 1'b1;
        endfunction

        task run_phase(uvm_phase phase);
            fifo_wr_burst_seq wseq;
            fifo_rd_burst_seq rseq;
            phase.raise_objection(this);
            do_reset();

            // 1. Deliberate read on empty -> verify underflow pulse
            rseq = fifo_rd_burst_seq::type_id::create("udf_seq");
            rseq.num_words = 2; rseq.force_when_empty = 1'b1;
            rseq.start(env.rd_agt.sqr);
            repeat (3) @(posedge vif.rclk);
            if (env.rd_agt.mon.underflow_events != 2)
                `uvm_error("STRESS", "Expected two rejected reads and two underflow pulses")

            // 2. Fill completely to full + verify prog_full, almost_full, full
            //    (In FWFT mode, the 2-entry output prefetch buffer adds +2 effective capacity,
            //     matching Xilinx FIFO Generator FWFT actual depth = WRITE_DEPTH + 2.)
            begin
                int fill_words = 0;
                while (!vif.full && fill_words < cfg.WRITE_DEPTH + 6) begin
                    wseq = fifo_wr_burst_seq::type_id::create($sformatf("fill_%0d", fill_words));
                    wseq.num_words = 1; wseq.seed_offset = fill_words;
                    wseq.start(env.wr_agt.sqr);
                    fill_words++;
                    repeat (3) @(posedge vif.wclk); // allow CDC/FWFT prefetch to settle
                end
                if (!vif.full || !vif.almost_full || !vif.prog_full)
                    `uvm_error("STRESS", $sformatf("Expected full/afull/pfull all 1 after %0d writes, got %b/%b/%b",
                        fill_words, vif.full, vif.almost_full, vif.prog_full))

                // 3. Deliberate write on full -> verify overflow pulse & zero corruption
                wseq = fifo_wr_burst_seq::type_id::create("ovf_seq");
                wseq.num_words = 2; wseq.force_when_full = 1'b1; wseq.seed_offset = 9999;
                wseq.start(env.wr_agt.sqr);
                repeat (3) @(posedge vif.wclk);
                if (env.wr_agt.mon.overflow_events != 2)
                    `uvm_error("STRESS", "Expected two rejected writes and two overflow pulses")

                // 4. Drain completely -> verify exact data & empty/almost_empty/prog_empty
                rseq = fifo_rd_burst_seq::type_id::create("drain_seq");
                rseq.num_words = (fill_words * cfg.WRITE_WIDTH) / cfg.READ_WIDTH;
                expected_wr = fill_words + cfg.WRITE_DEPTH * 5 + cfg.WRITE_DEPTH / 2;
                expected_rd = rseq.num_words + cfg.READ_DEPTH * 5;
                rseq.start(env.rd_agt.sqr);
                repeat (6) @(posedge vif.rclk);
                if (!vif.empty || !vif.almost_empty || !vif.prog_empty)
                    `uvm_error("STRESS", "Expected empty/aempty/pempty all 1 after drain")
            end

            // 5. Simultaneous R+W wrap-around stress (4x depth)
            wseq = fifo_wr_burst_seq::type_id::create("wrap_w");
            rseq = fifo_rd_burst_seq::type_id::create("wrap_r");
            wseq.num_words = cfg.WRITE_DEPTH * 4; wseq.seed_offset = 1000;
            rseq.num_words = cfg.READ_DEPTH  * 4;
            fork
                wseq.start(env.wr_agt.sqr);
                rseq.start(env.rd_agt.sqr);
            join
            repeat (8) @(posedge vif.rclk);

            // 6. Mid-flight async reset & clean recovery
            wseq = fifo_wr_burst_seq::type_id::create("pre_rst_w");
            wseq.num_words = cfg.WRITE_DEPTH / 2; wseq.seed_offset = 5000;
            wseq.start(env.wr_agt.sqr);
            repeat (3) @(posedge vif.wclk);
            if (env.sb.lane_q.size() != wseq.num_words * env.sb.wr_lanes)
                `uvm_error("STRESS", "Unexpected number of queued lanes before reset")
            do_reset();
            env.sb.clear_queue();

            // Post-reset clean burst
            wseq = fifo_wr_burst_seq::type_id::create("post_rst_w");
            rseq = fifo_rd_burst_seq::type_id::create("post_rst_r");
            wseq.num_words = cfg.WRITE_DEPTH; wseq.seed_offset = 7000;
            rseq.num_words = cfg.READ_DEPTH;
            fork
                wseq.start(env.wr_agt.sqr);
                rseq.start(env.rd_agt.sqr);
            join
            repeat (10) @(posedge vif.rclk);

            if (!env.cov.cov_rst_rec || !env.cov.cov_wr_wrap || !env.cov.cov_rd_wrap)
                `uvm_error("STRESS", "Missing reset recovery or logical wrap event")
            phase.drop_objection(this);
        endtask
    endclass

    // -------------------------------------------------------------------------
    // Asymmetric Width Test (works for 32->256, 256->32, etc.)
    // -------------------------------------------------------------------------
    class fifo_asym_test extends fifo_base_test;
        `uvm_component_utils(fifo_asym_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void configure_case();
            cfg.case_name      = $sformatf("Asym_%0dto%0d_FWFT%0d", cfg.WRITE_WIDTH, cfg.READ_WIDTH, cfg.FWFT_MODE);
            cfg.wclk_period_ns = 10.0;
            cfg.rclk_period_ns = 14.0;
            cfg.rclk_phase_ns  = 2.0;
        endfunction

        task run_phase(uvm_phase phase);
            fifo_wr_burst_seq wseq;
            fifo_rd_burst_seq rseq;
            phase.raise_objection(this);
            do_reset();

            // Fill full depth, then drain full depth (checks partial-group visibility & exact packing)
            wseq = fifo_wr_burst_seq::type_id::create("asym_w1");
            wseq.num_words = cfg.WRITE_DEPTH;
            wseq.start(env.wr_agt.sqr);
            repeat (6) @(posedge vif.rclk);
            rseq = fifo_rd_burst_seq::type_id::create("asym_r1");
            rseq.num_words = cfg.READ_DEPTH;
            rseq.start(env.rd_agt.sqr);
            repeat (6) @(posedge vif.rclk);

            // Concurrent streaming for 2x depth
            wseq = fifo_wr_burst_seq::type_id::create("asym_w2");
            rseq = fifo_rd_burst_seq::type_id::create("asym_r2");
            wseq.num_words = cfg.WRITE_DEPTH * 2; wseq.seed_offset = 4096;
            rseq.num_words = cfg.READ_DEPTH  * 2;
            fork
                wseq.start(env.wr_agt.sqr);
                rseq.start(env.rd_agt.sqr);
            join
            repeat (10) @(posedge vif.rclk);

            expected_wr = cfg.WRITE_DEPTH * 3;
            expected_rd = cfg.READ_DEPTH * 3;
            phase.drop_objection(this);
        endtask
    endclass

    // -------------------------------------------------------------------------
    // Single-Clock Synchronous Mode Test (FIFO_ASYNC = 0)
    // -------------------------------------------------------------------------
    class fifo_sync_test extends fifo_base_test;
        `uvm_component_utils(fifo_sync_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction
        function void configure_case();
            cfg.case_name      = $sformatf("SyncMode_FWFT%0d", cfg.FWFT_MODE);
            cfg.wclk_period_ns = 10.0;
            cfg.rclk_period_ns = 10.0;
            cfg.rclk_phase_ns  = 0.0;
        endfunction

        task run_phase(uvm_phase phase);
            fifo_wr_burst_seq wseq;
            fifo_rd_burst_seq rseq;
            phase.raise_objection(this);
            do_reset();

            // Simultaneous continuous streaming over 4x depth + fill/drain cycles
            wseq = fifo_wr_burst_seq::type_id::create("sw1");
            rseq = fifo_rd_burst_seq::type_id::create("sr1");
            wseq.num_words = cfg.WRITE_DEPTH * 4;
            rseq.num_words = cfg.READ_DEPTH  * 4;
            fork
                wseq.start(env.wr_agt.sqr);
                rseq.start(env.rd_agt.sqr);
            join
            repeat (8) @(posedge vif.wclk);

            // Fill to exact full then simultaneous drain+write
            wseq = fifo_wr_burst_seq::type_id::create("sw2");
            wseq.num_words = cfg.WRITE_DEPTH; wseq.seed_offset = 500;
            wseq.start(env.wr_agt.sqr);
            wseq = fifo_wr_burst_seq::type_id::create("sw3");
            rseq = fifo_rd_burst_seq::type_id::create("sr3");
            wseq.num_words = cfg.WRITE_DEPTH; wseq.seed_offset = 900;
            rseq.num_words = cfg.READ_DEPTH * 2;
            fork
                wseq.start(env.wr_agt.sqr);
                rseq.start(env.rd_agt.sqr);
            join
            repeat (8) @(posedge vif.wclk);

            expected_wr = cfg.WRITE_DEPTH * 6;
            expected_rd = cfg.READ_DEPTH * 6;
            if (!env.cov.cov_sim_rw)
                `uvm_error("SYNC", "No simultaneous accepted write and read observed")
            phase.drop_objection(this);
        endtask
    endclass
endpackage
