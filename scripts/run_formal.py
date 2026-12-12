"""Yosys SAT checks of the dual-clock FIFO. Python 3 and yosys or yowasp-yosys."""
from pathlib import Path
import importlib.util
import re
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
TB = ROOT / "tb/formal"


def yosys(*args, cwd=None):
    exe = shutil.which("yosys") or shutil.which("yowasp-yosys")
    if exe:
        cmd = [exe]
    elif importlib.util.find_spec("yowasp_yosys"):
        cmd = [sys.executable, "-c",
               "from yowasp_yosys import run_yosys; import sys; sys.exit(run_yosys(sys.argv[1:]))"]
    else:
        raise SystemExit("Install Yosys or run python -m pip install yowasp-yosys")
    run = subprocess.run(cmd + list(args), cwd=cwd, timeout=180, stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, text=True, errors="replace")
    if run.returncode:
        raise SystemExit(run.stdout[-5000:])
    return run.stdout


def replace_once(source, old, new):
    if source.count(old) != 1 or old == new:
        raise SystemExit(f"Check RTL anchor: {old}")
    return source.replace(old, new)


def observe(name, rtl):
    """Add verification-only outputs for the first CDC stage and RAM bits."""
    if name == "fifo_cdc_sync":
        rtl = replace_once(rtl, ") (\n", ") (\n    output wire [WIDTH-1:0] f_first,\n")
        rtl = replace_once(rtl, "endmodule", "assign f_first = sync_pipe[0];\nendmodule")
    if name == "fifo_mem":
        rtl = replace_once(rtl, ") (\n", ") (\n    output wire [3:0] f_contents,\n")
        ram = '(* ram_style = "distributed" *) reg [LANE_WIDTH-1:0] mem [0:DEPTH-1];'
        rtl = replace_once(rtl, ram, ram + "\nassign f_contents = {mem[3],mem[2],mem[1],mem[0]};")
    if name == "config_fifo":
        rtl = replace_once(rtl, "    // Derived geometry",
                           "    wire [2:0] f_wgray1, f_rgray1;\n    wire [3:0] f_ram;\n"
                           "    wire [1:0] f_fwft_occ;")
        rtl = replace_once(rtl, "assign rd_cnt_eff", "assign f_fwft_occ = fwft_occ;\n"
                           "            assign rd_cnt_eff")
        for instance, tap in (("u_sync_r2w", ".f_first(f_rgray1)"),
                              ("u_sync_w2r", ".f_first(f_wgray1)"),
                              ("u_mem", ".f_contents(f_ram)")):
            rtl = replace_once(rtl, instance + " (", instance + " (" + tap + ",")
    if name in ("config_fifo", "fifo_fwft_adapter"):
        harness = "async_fifo.svh" if name == "config_fifo" else "fwft.svh"
        rtl = replace_once(rtl, "endmodule", (TB / harness).read_text(encoding="utf-8") + "\nendmodule")
    return rtl


def check(fwft, mutation=None):
    with tempfile.TemporaryDirectory(prefix="fifo_sat_") as tmp:
        work = Path(tmp)
        files = []
        for path in sorted((ROOT / "rtl").glob("*.v")):
            if path.stem == "config_fifo_axis":
                continue
            rtl = path.read_text(encoding="utf-8")
            if mutation and mutation[0] == path.stem:
                rtl = replace_once(rtl, *mutation[1:])
            (work / path.name).write_text(observe(path.stem, rtl), encoding="utf-8")
            files.append(path.name)
        mode = ("-seq 20 -falsify -dump_json witness.json" if mutation else
                "-tempinduct -maxsteps 5 -verify")
        script = ("read_verilog -formal -sv " + " ".join(files) + "\n"
                  "chparam -set WRITE_WIDTH 1 -set READ_WIDTH 1 -set WRITE_DEPTH 4 "
                  f"-set FWFT_MODE {int(fwft)} -set RESET_SYNC_EN 0 config_fifo\n"
                  "prep -top config_fifo -flatten\nmemory_map\nclk2fflogic\nopt\n"
                  "select -assert-min 12 t:$assert\nselect -assert-count 2 t:$assume\n"
                  f"sat -set-assumes -prove-asserts {mode}\n")
        if not mutation:
            # Check non-vacuity. Reach a full RAM, wrap both addresses and
            # observe valid data after four accepted core reads.
            script += ("sat -set-assumes -seq 24 -set-at 11 stored 4 "
                       "-set-at 24 writes 4 -set-at 24 reads 4 -set-at 24 valid 1\n")
        (work / "run.ys").write_text(script, encoding="utf-8")
        log = yosys("-Q", "-T", "-s", "run.ys", cwd=work)
        if mutation:
            if "SAT proof finished - model found: FAIL!" not in log or not (work / "witness.json").is_file():
                raise SystemExit(log[-4000:])
            return
        lengths = re.findall(r"Base case for induction length (\d+) proven", log)
        if (not lengths or "Induction step proven: SUCCESS!" not in log or
                "SAT solving finished - model found:" not in log):
            raise SystemExit(log[-4000:])
        return f"PASS async FWFT_MODE={int(fwft)} induction k={lengths[-1]}, full/wrap/valid witness"


def report(name, lines):
    summary = "\n".join(lines) + "\n"
    print(summary, end="")
    (ROOT / "results").mkdir(exist_ok=True)
    (ROOT / "results" / f"{name}_summary.txt").write_text(summary, encoding="utf-8")


if __name__ == "__main__":
    results = [yosys("-V").strip().splitlines()[-1],
               "SAT temporal induction, clk2fflogic. Arbitrary wclk/rclk including simultaneous edges.",
               "config_fifo: 1-bit symmetric, depth 4, LUTRAM, 2 CDC stages, HIGH_PERFORMANCE=0.",
               "RESET_SYNC_EN=0, common reset asserted initially. Digital model only.",
               "Gray, local progress, pointer distance, safety, flags, RAM order and FWFT queue."]
    results.extend(check(mode) for mode in (0, 1))
    report("formal", results)
