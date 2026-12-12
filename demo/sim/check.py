"""Run the dual-clock FIFO demo against a deterministic 32-bit data model."""
from pathlib import Path
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
WORDS = 65553
MASK = (1 << 32) - 1
SEEDS = (1, 0xD00DFEED, 0xFFFFFFFF)


def signature(seed):
    """Independent xorshift32 source and one-bit rotate/XOR checksum."""
    x = seed
    digest = 0
    for _ in range(WORDS):
        digest = (((digest << 1) & MASK) | (digest >> 31)) ^ x
        x ^= (x << 13) & MASK
        x ^= x >> 17
        x ^= (x << 5) & MASK
    return digest


def main():
    rtl = HERE.parents[1] / "rtl"
    with tempfile.TemporaryDirectory(prefix="fifo_demo_") as tmp:
        subprocess.run(["iverilog", "-g2012", "-s", "tb_fifo_demo", "-o", "sim.vvp",
                        *sorted(rtl.glob("*.v")), HERE.parent / "fifo_backend.v",
                        HERE / "tb_fifo_demo.v"], cwd=tmp, check=True, timeout=120)
        sim = subprocess.run(["vvp", "sim.vvp"], cwd=tmp, stdout=subprocess.PIPE,
                             text=True, timeout=300)
    records = [line.split()[1:] for line in sim.stdout.splitlines() if line.startswith("RESULT ")]
    if sim.returncode or "PASS tb_fifo_demo" not in sim.stdout or len(records) != len(SEEDS):
        raise RuntimeError(sim.stdout[-1200:])
    for seed, fields in zip(SEEDS, records):
        values = [int(v, 16) for v in fields]
        expected = [0x3A, WORDS, WORDS, signature(seed), 0, 0x1FFFF, 514]
        if len(values) != 10 or values[:7] != expected or values[-1] != seed:
            raise ValueError(f"FIFO check failed for seed 0x{seed:08x}: {fields}")
        stalls, clocks = values[7:9]
        if not (0 < stalls < 2**20 and WORDS < clocks < 2**20 - 1):
            raise ValueError(f"Invalid stall count or watchdog timeout: {fields}")
        print(f"seed={seed:08x} words={WORDS} signature={values[3]:08x} stalls={stalls}")
    print(f"PASS FIFO demo, {len(SEEDS) * WORDS} words, overflow and underflow probes")


if __name__ == "__main__":
    main()
