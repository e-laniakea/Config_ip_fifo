"""Check paired FIFO configurations in Icarus and explore the FWFT state graph."""
from pathlib import Path
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]


def run(*cmd):
    result = subprocess.run(cmd, cwd=ROOT, text=True, errors="replace",
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=180)
    if result.returncode or "ERROR:" in result.stdout or "FATAL:" in result.stdout:
        raise SystemExit(result.stdout)
    return result.stdout


def main():
    summary = [run("iverilog", "-V").splitlines()[0]]
    with tempfile.TemporaryDirectory(prefix="fifo_matrix_") as tmp:
        sim = Path(tmp) / "cases.vvp"
        run("iverilog", "-g2012", "-s", "fifo_matrix_tb", "-o", sim,
            "tb/sweep/fifo_matrix_tb.sv", *sorted((ROOT / "rtl").glob("*.v")))
        for log, banner in [(run("vvp", sim), "PASS 224"),
                            (run(sys.executable, "scripts/check_fwft.py"), "PASS FWFT")]:
            lines = [line for line in log.splitlines() if line.startswith(banner)]
            if len(lines) != 1:
                raise SystemExit(log)
            summary.extend(lines)
    output = "\n".join(summary) + "\n"
    print(output, end="")
    (ROOT / "results").mkdir(exist_ok=True)
    (ROOT / "results/matrix_summary.txt").write_text(output, encoding="utf-8")


if __name__ == "__main__":
    main()
