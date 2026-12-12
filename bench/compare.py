#!/usr/bin/env python3
"""
Parse UVM 1.2 + Xilinx Vivado 2022.2 FIFO Generator v13.2 simulation and
Artix-7 (xc7a35tcpg236-1) Out-of-Context synthesis reports, export structured
CSVs under results/, and render comparison figures under docs/images/.
"""
from __future__ import annotations

import csv
import pathlib
import re
import sys
import math
import hashlib
import json
from typing import Dict, List, Tuple

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
BUILD_DIR = REPO_ROOT / "build"
RPT_DIR = BUILD_DIR / "synth_reports"
RESULTS_DIR = REPO_ROOT / "results"
IMG_DIR = REPO_ROOT / "docs" / "images"

SYNTH_CONFIGS: List[Tuple[str, str]] = [
    ("async_bram_std_32x512",        "A: Async BRAM\nStd 32x512"),
    ("async_bram_fwft_32x512",       "B: Async BRAM\nFWFT 32x512"),
    ("async_lutram_fwft_32x64",      "C: Async LUTRAM\nFWFT 32x64"),
    ("async_asym_32to256_bram_fwft", "D: Async BRAM\nAsym 32->256"),
    ("sync_bram_fwft_32x512",        "E: Sync BRAM\nFWFT 32x512"),
]

CASE_SHORT_LABELS: Dict[str, str] = {
    "Case1_80to50MHz_NoIdle":      "Case 1\n80->50M\n0/0 idle",
    "Case3_80to50MHz_Duty50_25":   "Case 3\n80->50M\n50%/25%",
    "Case5_30to50MHz_NoIdle":      "Case 5\n30->50M\n0/0 idle",
    "Case6_30to50MHz_Idle1_3":     "Case 6\n30->50M\n1/3 idle",
    "Case7_30to30MHz_PhaseShift":  "Case 7\n30->30M\nPhase",
    "Case8_50to50MHz_Idle1_3":     "Case 8\n50->50M\n1/3 idle",
    "Case9_100MHz_Burst160_8of10": "Case 9\n100M\n160,8/10",
    "Case10_25to100MHz_25pctWin":  "Case 10\n25->100M\n25% win",
}


def load_depth_csv(path: pathlib.Path) -> Dict[str, dict]:
    rows: Dict[str, dict] = {}
    with path.open("r", encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            if row["case_name"] in rows:
                raise ValueError(f"Duplicate case in {path}: {row['case_name']}")
            rows[row["case_name"]] = {
                "case_name": row["case_name"],
                "core": row["core"],
                "pdf_min_depth": int(row["pdf_min_depth"]),
                "fifo_depth": int(row["fifo_depth"]),
                "peak_live_occ": int(row["peak_live_occ"]),
                "first_lat_ns": float(row["first_lat_ns"]),
                "burst_dur_ns": float(row["burst_dur_ns"]),
                "wr_words": int(row["wr_words"]),
                "rd_words": int(row["rd_words"]),
            }
    if set(rows) != set(CASE_SHORT_LABELS):
        raise ValueError(f"Expected eight distinct depth cases in {path}")
    for name, minimum, depth, words in zip(CASE_SHORT_LABELS, (45,83,1,20,1,60,32,75),
            (64,128,16,32,16,64,64,128), (120,120,120,120,120,120,160,100)):
        r = rows[name]
        want = "Config_ip_fifo" if path.name.startswith("uvm_") else "Xilinx_FIFO_Gen"
        if (r["core"], r["pdf_min_depth"], r["fifo_depth"], r["wr_words"], r["rd_words"]) != (
                want, minimum, depth, words, words):
            raise ValueError(f"{path}: wrong parameters or transfer counts for {name}")
        if not 0 < r["peak_live_occ"] <= depth + 2 or not all(
                math.isfinite(r[key]) and r[key] > 0 for key in ("first_lat_ns", "burst_dur_ns")):
            raise ValueError(f"{path}: invalid metrics for {name}")
    return rows


def validate_cache(kind, refresh):
    # Reuse requires the same sources, parameters and exact output files.
    files = list((REPO_ROOT/"rtl").glob("*.v"))
    bench = REPO_ROOT/"bench/vivado"
    if kind == "sim":
        files.extend((REPO_ROOT/"tb/uvm").glob("*.sv"))
        files.extend([REPO_ROOT/"scripts/run_uvm.ps1", bench/"xfifo_tb.sv", bench/"xfifo_sim.tcl"])
        for prefix in ("uvm", "xfifo"):
            csv_file = BUILD_DIR/f"{prefix}_depth_metrics.csv"
            load_depth_csv(csv_file)
            files.append(csv_file)
    else:
        files.extend([bench/"synth_compare.tcl", REPO_ROOT/"constraints/config_fifo_cdc.tcl"])
        for cfg, _ in SYNTH_CONFIGS:
            for tag in ("ours", "ours_hp", "xilinx"):
                files.extend(RPT_DIR/f"{tag}_{cfg}_{r}.rpt" for r in ("util","timing"))
    manifest = {f.relative_to(REPO_ROOT).as_posix():hashlib.sha256(f.read_bytes()).hexdigest()
                for f in sorted(files)}
    cache = BUILD_DIR / f"verified_{kind}.json"
    if refresh:
        cache.write_text(json.dumps(manifest, indent=2))
    elif not cache.exists() or json.loads(cache.read_text()) != manifest:
        raise RuntimeError(f"Unverified or stale {kind} results. Rerun scripts/run_benchmark.ps1")


def parse_util_report(path: pathlib.Path) -> dict:
    txt = path.read_text(encoding="utf-8", errors="replace")

    def grab_num(pattern: str, default: float = 0.0) -> float:
        m = re.search(pattern, txt, flags=re.MULTILINE)
        if not m:
            raise ValueError(f"Missing utilization field in {path}: {pattern}")
        return float(m.group(1))

    luts = int(round(grab_num(r"^\|\s*Slice LUTs\*?\s*\|\s*([0-9.]+)\s*\|")))
    lut_logic = int(round(grab_num(r"^\|\s*LUT as Logic\s*\|\s*([0-9.]+)\s*\|")))
    lut_mem = int(round(grab_num(r"^\|\s*LUT as Memory\s*\|\s*([0-9.]+)\s*\|")))
    ffs = int(round(grab_num(r"^\|\s*Slice Registers\s*\|\s*([0-9.]+)\s*\|")))
    bram_tiles = grab_num(r"^\|\s*Block RAM Tile\s*\|\s*([0-9.]+)\s*\|")
    ramb36 = int(round(grab_num(r"^\|\s*RAMB36/FIFO\*?\s*\|\s*([0-9.]+)\s*\|")))
    ramb18 = int(round(grab_num(r"^\|\s*RAMB18\s*\|\s*([0-9.]+)\s*\|")))
    ramb18_eq = ramb36 * 2 + ramb18
    return {
        "luts": luts,
        "lut_logic": lut_logic,
        "lut_mem": lut_mem,
        "ffs": ffs,
        "bram_tiles": bram_tiles,
        "ramb36": ramb36,
        "ramb18": ramb18,
        "ramb18_eq": ramb18_eq,
    }


def parse_timing_report(path: pathlib.Path, period_ns: float = 10.0) -> dict:
    txt = path.read_text(encoding="utf-8", errors="replace")
    m = re.search(
        r"WNS\(ns\).*?\n\s*-+.*?\n\s*([-+]?[0-9]+\.[0-9]+|NA)(?:\s+\S+){3}\s+([-+]?[0-9]+\.[0-9]+|NA)",
        txt,
        flags=re.DOTALL,
    )
    if not m or m.group(1) == "NA":
        raise RuntimeError(f"Failed to parse WNS from {path}")
    wns = float(m.group(1))
    crit_ns = period_ns - wns
    est_fmax = 1000.0 / crit_ns if crit_ns > 0.0 else 0.0
    return {"wns_ns": wns, "whs_ns": float(m.group(2)), "est_fmax_mhz": round(est_fmax, 2)}


def build_depth_comparison() -> Tuple[List[str], Dict[str, dict], Dict[str, dict]]:
    ours = load_depth_csv(BUILD_DIR / "uvm_depth_metrics.csv")
    xil = load_depth_csv(BUILD_DIR / "xfifo_depth_metrics.csv")
    cases = list(CASE_SHORT_LABELS.keys())

    out_csv = RESULTS_DIR / "depth_cases_metrics.csv"
    with out_csv.open("w", encoding="utf-8", newline="") as f:
        w = csv.writer(f)
        w.writerow([
            "case_name", "pdf_min_depth", "fifo_depth",
            "ours_peak_occ", "xilinx_peak_occ",
            "ours_first_lat_ns", "xilinx_first_lat_ns",
            "ours_burst_dur_ns", "xilinx_burst_dur_ns",
            "wr_words", "rd_words",
        ])
        for c in cases:
            o = ours[c]
            x = xil[c]
            w.writerow([
                c, o["pdf_min_depth"], o["fifo_depth"],
                o["peak_live_occ"], x["peak_live_occ"],
                f"{o['first_lat_ns']:.3f}", f"{x['first_lat_ns']:.3f}",
                f"{o['burst_dur_ns']:.3f}", f"{x['burst_dur_ns']:.3f}",
                o["wr_words"], o["rd_words"],
            ])
    return cases, ours, xil


def build_hardware_comparison() -> List[dict]:
    rows: List[dict] = []
    for cfg_key, _ in SYNTH_CONFIGS:
        for core_tag, core_label in [("ours", "Config_ip_fifo"), ("ours_hp", "Config_ip_fifo_HP"), ("xilinx", "Xilinx_FIFO_Gen")]:
            util = parse_util_report(RPT_DIR / f"{core_tag}_{cfg_key}_util.rpt")
            tim = parse_timing_report(RPT_DIR / f"{core_tag}_{cfg_key}_timing.rpt", period_ns=10.0)
            row = {"config": cfg_key, "core": core_label, **util, **tim}
            rows.append(row)

    out_csv = RESULTS_DIR / "hardware_metrics.csv"
    fieldnames = [
        "config", "core", "luts", "lut_logic", "lut_mem",
        "ffs", "bram_tiles", "ramb36", "ramb18", "ramb18_eq",
        "wns_ns", "whs_ns", "est_fmax_mhz",
    ]
    with out_csv.open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fieldnames)
        w.writeheader()
        w.writerows(rows)
    return rows


def plot_depth_comparison(cases: List[str], ours: Dict[str, dict], xil: Dict[str, dict]) -> None:
    plt.rcParams.update({
        "font.family": "DejaVu Sans",
        "axes.edgecolor": "#CBD5E1",
        "axes.linewidth": 0.9,
    })

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(16.0, 6.2), dpi=180)
    fig.patch.set_facecolor("white")

    # Panel A: Peak Live Occupancy vs Theoretical PDF Min Depth
    x = np.arange(len(cases))
    w = 0.26
    pdf_vals = [ours[c]["pdf_min_depth"] for c in cases]
    our_occ = [ours[c]["peak_live_occ"] for c in cases]
    xil_occ = [xil[c]["peak_live_occ"] for c in cases]

    b1 = ax1.bar(x - w, pdf_vals, width=w, label="PDF Theoretical Min Depth", color="#94A3B8", edgecolor="#475569", linewidth=0.6)
    b2 = ax1.bar(x,     our_occ,  width=w, label="Config_ip_fifo (UVM Measured)", color="#2563EB", edgecolor="#1E40AF", linewidth=0.6)
    b3 = ax1.bar(x + w, xil_occ,  width=w, label="Xilinx FIFO Gen v13.2 (XSim Measured)", color="#EA580C", edgecolor="#9A3412", linewidth=0.6)

    for bars in (b1, b2, b3):
        for bar in bars:
            h = bar.get_height()
            ax1.annotate(
                f"{int(h)}",
                xy=(bar.get_x() + bar.get_width() / 2.0, h),
                xytext=(0, 3),
                textcoords="offset points",
                ha="center", va="bottom", fontsize=7.5, fontweight="bold", color="#1E293B",
            )

    ax1.set_xticks(x)
    ax1.set_xticklabels([CASE_SHORT_LABELS[c] for c in cases], fontsize=8.0)
    ax1.set_ylabel("FIFO Words", fontsize=10, fontweight="bold", color="#0F172A")
    ax1.set_title("(A) Peak Live Occupancy vs. Textbook Depth Formula", fontsize=11.5, fontweight="bold", color="#0F172A", pad=10)
    ax1.set_ylim(0, max(max(our_occ), max(xil_occ)) * 1.22)
    ax1.grid(axis="y", linestyle="--", alpha=0.45, color="#CBD5E1")
    ax1.set_axisbelow(True)
    ax1.legend(loc="upper right", frameon=True, facecolor="white", edgecolor="#CBD5E1", fontsize=8.5)

    # Panel B: First-Word Write-to-Read CDC Latency (Cases 1..9 continuous read)
    cont_cases = [c for c in cases if not c.startswith("Case10")]
    x2 = np.arange(len(cont_cases))
    w2 = 0.34
    our_lat = [ours[c]["first_lat_ns"] for c in cont_cases]
    xil_lat = [xil[c]["first_lat_ns"] for c in cont_cases]

    l1 = ax2.bar(x2 - w2 / 2, our_lat, width=w2, label="Config_ip_fifo (FWFT)", color="#2563EB", edgecolor="#1E40AF", linewidth=0.6)
    l2 = ax2.bar(x2 + w2 / 2, xil_lat, width=w2, label="Xilinx FIFO Gen v13.2 (FWFT)", color="#EA580C", edgecolor="#9A3412", linewidth=0.6)

    for bars in (l1, l2):
        for bar in bars:
            h = bar.get_height()
            ax2.annotate(
                f"{h:.1f}",
                xy=(bar.get_x() + bar.get_width() / 2.0, h),
                xytext=(0, 3),
                textcoords="offset points",
                ha="center", va="bottom", fontsize=7.8, fontweight="bold", color="#1E293B",
            )

    ax2.set_xticks(x2)
    ax2.set_xticklabels([CASE_SHORT_LABELS[c] for c in cont_cases], fontsize=8.0)
    ax2.set_ylabel("First-Word CDC Latency (ns)", fontsize=10, fontweight="bold", color="#0F172A")
    ax2.set_title("(B) First-Word Write-to-Read Latency (FWFT Async BRAM)", fontsize=11.5, fontweight="bold", color="#0F172A", pad=10)
    ax2.set_ylim(0, max(xil_lat) * 1.24)
    ax2.grid(axis="y", linestyle="--", alpha=0.45, color="#CBD5E1")
    ax2.set_axisbelow(True)
    ax2.legend(loc="upper left", frameon=True, facecolor="white", edgecolor="#CBD5E1", fontsize=8.5)

    c10_o = ours["Case10_25to100MHz_25pctWin"]["first_lat_ns"]
    c10_x = xil["Case10_25to100MHz_25pctWin"]["first_lat_ns"]
    ax2.text(
        0.98, 0.96,
        f"Note: Case 10 has 3000 ns read-idle window\n(Config_ip_fifo: {c10_o:.1f} ns | Xilinx: {c10_x:.1f} ns)",
        transform=ax2.transAxes, ha="right", va="top", fontsize=7.8,
        bbox=dict(boxstyle="round,pad=0.35", facecolor="#F8FAFC", edgecolor="#CBD5E1"),
        color="#334155",
    )

    fig.suptitle(
        "Behavioral Verification on fifodepthcalculationmadeeasy2.pdf Scenarios: Config_ip_fifo vs. Xilinx FIFO Generator v13.2",
        fontsize=12.8, fontweight="bold", color="#0F172A", y=0.98,
    )
    fig.tight_layout(rect=[0, 0, 1, 0.94])
    out_path = IMG_DIR / "depth_cases_comparison.png"
    fig.savefig(out_path, dpi=180)
    plt.close(fig)
    print(f"Saved {out_path}")


def plot_hardware_comparison(rows: List[dict]) -> None:
    plt.rcParams.update({
        "font.family": "DejaVu Sans",
        "axes.edgecolor": "#CBD5E1",
        "axes.linewidth": 0.9,
    })

    by_key = {(r["config"], r["core"]): r for r in rows}
    cfg_keys = [k for k, _ in SYNTH_CONFIGS]
    cfg_labels = [lbl for _, lbl in SYNTH_CONFIGS]
    x = np.arange(len(cfg_keys))
    w = 0.265

    fig, axes = plt.subplots(2, 2, figsize=(15.5, 9.0), dpi=180)
    fig.patch.set_facecolor("white")

    panels = [
        (axes[0, 0], "luts",         "Slice LUTs",                 "(A) Slice LUT Utilization (Lower is Better)",         "{:.0f}"),
        (axes[0, 1], "ffs",          "Slice Registers (FFs)",      "(B) Flip-Flop Utilization (Lower is Better)",         "{:.0f}"),
        (axes[1, 0], "ramb18_eq",    "RAMB18 Equivalents",         "(C) Block RAM Footprint (RAMB18 Eq., Lower is Better)", "{:.0f}"),
        (axes[1, 1], "est_fmax_mhz", "Estimated Fmax (MHz)",       "(D) Post-Synthesis Est. Fmax @ 100 MHz Target (Higher is Better)", "{:.1f}"),
    ]

    for ax, metric, ylabel, title, fmt in panels:
        o_vals = [by_key[(k, "Config_ip_fifo")][metric] for k in cfg_keys]
        h_vals = [by_key[(k, "Config_ip_fifo_HP")][metric] for k in cfg_keys]
        x_vals = [by_key[(k, "Xilinx_FIFO_Gen")][metric] for k in cfg_keys]

        b1 = ax.bar(x - w, o_vals, width=w, label="Config_ip_fifo", color="#2563EB", edgecolor="#1E40AF", linewidth=0.6)
        b2 = ax.bar(x + w, x_vals, width=w, label="Xilinx FIFO Gen v13.2", color="#EA580C", edgecolor="#9A3412", linewidth=0.6)

        bh = ax.bar(x, h_vals, width=w, label="Pipelined status", color="#008477")
        for bars in (b1, bh, b2):
            for bar in bars:
                h = bar.get_height()
                ax.annotate(
                    fmt.format(h),
                    xy=(bar.get_x() + bar.get_width() / 2.0, h),
                    xytext=(0, 3),
                    textcoords="offset points",
                    ha="center", va="bottom", fontsize=7.2, fontweight="bold", color="#1E293B",
                )

        if metric == "est_fmax_mhz":
            ax.axhline(100.0, linestyle=":", color="#16A34A", linewidth=1.3, label="100 MHz Constraint")

        ymax = max(max(o_vals), max(h_vals), max(x_vals), 1.0)
        ax.set_ylim(0, ymax * 1.34)
        ax.set_xticks(x)
        ax.set_xticklabels(cfg_labels, fontsize=8.4)
        ax.set_ylabel(ylabel, fontsize=9.8, fontweight="bold", color="#0F172A")
        ax.set_title(title, fontsize=11.0, fontweight="bold", color="#0F172A", pad=8)
        ax.grid(axis="y", linestyle="--", alpha=0.45, color="#CBD5E1")
        ax.set_axisbelow(True)
        ax.legend(loc="upper right", frameon=True, facecolor="white", edgecolor="#CBD5E1", fontsize=8.3)

    fig.suptitle(
        "Vivado 2022.2 Artix-7 (xc7a35tcpg236-1) Out-of-Context Synthesis: Config_ip_fifo vs. Xilinx FIFO Generator v13.2",
        fontsize=12.8, fontweight="bold", color="#0F172A", y=0.98,
    )
    fig.tight_layout(rect=[0, 0, 1, 0.94])
    out_path = IMG_DIR / "hardware_comparison.png"
    fig.savefig(out_path, dpi=180)
    plt.close(fig)
    print(f"Saved {out_path}")


def main() -> int:
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    IMG_DIR.mkdir(parents=True, exist_ok=True)

    validate_cache("sim", "--fresh-sim" in sys.argv)
    validate_cache("synth", "--fresh-synth" in sys.argv)
    cases, ours, xil = build_depth_comparison()
    hw_rows = build_hardware_comparison()

    print("\n=== Depth Cases Comparison ===")
    for c in cases:
        o, x = ours[c], xil[c]
        print(
            f"  {c:30s} | PDF={o['pdf_min_depth']:2d} | "
            f"Peak: Ours={o['peak_live_occ']:2d} Xil={x['peak_live_occ']:2d} | "
            f"FirstLat(ns): Ours={o['first_lat_ns']:7.2f} Xil={x['first_lat_ns']:7.2f}"
        )

    print("\n=== Artix-7 OOC Synthesis Comparison ===")
    for r in hw_rows:
        print(
            f"  {r['config']:30s} | {r['core']:15s} | "
            f"LUT={r['luts']:4d} (Log={r['lut_logic']:4d},Mem={r['lut_mem']:3d}) | "
            f"FF={r['ffs']:4d} | BRAM={r['bram_tiles']:4.1f} (R18eq={r['ramb18_eq']:2d}) | "
            f"WNS={r['wns_ns']:6.3f} ns | Fmax={r['est_fmax_mhz']:6.2f} MHz"
        )

    plot_depth_comparison(cases, ours, xil)
    plot_hardware_comparison(hw_rows)
    return 0


if __name__ == "__main__":
    sys.exit(main())
