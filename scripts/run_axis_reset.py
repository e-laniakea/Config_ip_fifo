"""Check the AXI-Stream FIFO under separate and joint resets using Icarus."""
from itertools import product
from pathlib import Path
import tempfile

from run_matrix import ROOT, run


def main():
    summary = [run("iverilog", "-V").splitlines()[0]]
    rtl = sorted((ROOT / "rtl").glob("*.v"))
    with tempfile.TemporaryDirectory(prefix="fifo_axis_reset_") as tmp:
        sim = Path(tmp) / "axis_reset.vvp"
        for asynchronous, piped, stages in product((0, 1), (0, 1), (2, 3)):
            run("iverilog", "-g2012", "-Wall", "-s", "axis_reset_tb", "-o", sim,
                f"-Paxis_reset_tb.FIFO_ASYNC={asynchronous}",
                f"-Paxis_reset_tb.HIGH_PERFORMANCE={piped}",
                f"-Paxis_reset_tb.SYNC_STAGES={stages}",
                "tb/sweep/axis_reset_tb.sv", *rtl)
            log = run("vvp", sim)
            banner = (f"PASS axis_reset async={asynchronous} high_performance={piped} "
                      f"sync_stages={stages} capacity=6 transfers=18")
            if log.splitlines().count(banner) != 1:
                raise SystemExit(f"Expected {banner}\n{log}")
            summary.append(banner)
    output = "\n".join(summary) + "\n"
    print(output, end="")
    (ROOT / "results").mkdir(exist_ok=True)
    (ROOT / "results/axis_reset_summary.txt").write_text(output, encoding="utf-8")


if __name__ == "__main__":
    main()
