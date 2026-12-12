"""Mutate only disposable copies of the synthesizable FIFO sources."""
from run_formal import check, report, yosys


# FWFT_MODE, description, source stem, exact old and new expressions.
MUTATIONS = (
    (0, "write through full", "fifo_wptr_ctrl", "wr_en & ~full_reg &", "wr_en &"),
    (0, "read through empty", "fifo_rptr_ctrl", "rd_en & ~empty_reg &", "rd_en &"),
    (0, "binary write crossing", "fifo_wptr_ctrl", "(wbinnext >> 1) ^ wbinnext", "wbinnext"),
    (0, "binary read crossing", "fifo_rptr_ctrl", "(rbinnext >> 1) ^ rbinnext", "rbinnext"),
    (0, "wrong full compare", "fifo_wptr_ctrl", "{~peer_rgray[", "{peer_rgray["),
    (0, "wrong empty compare", "fifo_rptr_ctrl", "rgraynext == peer_wgray", "rgraynext != peer_wgray"),
    (0, "short CDC chain", "fifo_cdc_sync", "dout = sync_pipe[STAGES-1]", "dout = sync_pipe[0]"),
    (0, "wrong write address", "config_fifo", ".waddr (waddr)", ".waddr (~waddr)"),
    (0, "wrong read address", "config_fifo", ".raddr (raddr)", ".raddr (~raddr)"),
    (0, "corrupt storage", "config_fifo", ".wdata (din)", ".wdata (~din)"),
    (0, "early read valid", "fifo_rptr_ctrl", "valid_reg     <= rd_accept;", "valid_reg     <= rd_en;"),
    (1, "over-prefetch", "fifo_fwft_adapter", "next_occ < 2'd2", "next_occ <= 2'd2"),
    (1, "wrong skid word", "fifo_fwft_adapter", "out_data   <= skid_data;", "out_data   <= ~skid_data;"),
    (1, "lose pending word", "fifo_fwft_adapter", "ram_valid <= core_rd_en;", "ram_valid <= 1'b0;"),
    (1, "ignore partial occupancy", "config_fifo", "assign sampled_occ = fwft_occ;",
     "assign sampled_occ = 0;"),
)


if __name__ == "__main__":
    results = [yosys("-V").strip().splitlines()[-1],
               "Unmodified controls, then single edits of temporary copies.",
               "KILLED requires a reachable SAT counterexample within 20 global clock samples.",
               "Elaboration errors, timeouts and survivors fail the run.", check(0), check(1)]
    for mode, name, block, old, new in MUTATIONS:
        check(mode, (block, old, new))
        results.append(f"KILLED  FWFT_MODE={mode}  {block:18}  {name}")
    results.append(f"PASS  {len(MUTATIONS)}/{len(MUTATIONS)} selected mutations detected")
    report("mutation", results)
