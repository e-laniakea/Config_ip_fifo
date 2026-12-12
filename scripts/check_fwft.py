"""Reachability check of the one-bit FWFT adapter using Icarus BLIF, no vvp.

The scratch copy samples reset on rclk because the Icarus BLIF target cannot
export asynchronous clear. Only the sampled transition relation is checked.
The RAM accepts a request when nonempty and returns one bit on the next cycle.
"""
from collections import deque
from itertools import product
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory


def require(ok, detail):
    if not ok:
        raise AssertionError(detail)


def load_netlist(path):
    """Decode the small .names/.latch subset emitted by iverilog -tblif."""
    nodes, ff = {}, {}
    for line in path.read_text().splitlines():
        words = line.split("#", 1)[0].split()
        if not words:
            continue
        op = words[0]
        if op == ".names":
            inputs, cubes = words[1:-1], []
            nodes[words[-1]] = (inputs, cubes)
        elif op == ".latch":
            require(words[3:5] == ["re", "rclk"], words)
            ff[words[2]] = words[1]
        elif op in (".model", ".inputs", ".outputs", ".end"):
            continue
        else:
            require(words[-1] in ("1", "0") and
                    (len(words) == 2 if inputs else len(words) == 1), words)
            if inputs:
                require(words[1] == "1" and len(words[0]) == len(inputs)
                        and set(words[0]) <= set("01-"), words)
            if words[-1] == "1":
                cubes.append(words[0] if inputs else "")
    require(set(ff) == {"out_valid", "ram_valid", "skid_valid",
                        "out_data", "skid_data"}, list(ff))

    def edge(state, data, empty, rd, reset=0):
        values = dict(zip(ff, state))
        values.update(core_dout=data, core_empty=empty, rd_en=rd,
                      rd_rst_busy=reset, rrst_n=1-reset)

        def read(name):
            if name not in values:
                signals, on_set = nodes[name]
                bits = "".join(str(read(s)) for s in signals)
                values[name] = int(any(all(x == "-" or x == y
                                           for x, y in zip(cube, bits))
                                       for cube in on_set))
            return values[name]

        next_state = tuple(read(d) for d in ff.values())
        occ = read("adapter_occ[0]") + 2*read("adapter_occ[1]")
        return next_state, occ, read("valid"), read("empty"), read("dout"), read("core_rd_en")
    return edge


def explore(edge):
    init = (0,)*5
    for old in product(range(2), repeat=5):
        for data, empty, rd in product(range(2), repeat=3):
            require(edge(old, data, empty, rd, reset=1)[0] == init, ("reset", old))
    # Queue includes one pending response when a read was just requested.
    # Vary even stale RAM output independently when no response is due.
    todo = deque([(init, (), None)])
    seen = set(todo)
    edges = 0
    while todo:
        state, queue, pending = todo.popleft()
        ram = (0, 1) if pending is None else (pending,)
        for data, empty, rd in product(ram, range(2), range(2)):
            nxt, occ, valid, is_empty, dout, get = edge(state, data, empty, rd)
            context = (state, queue, pending, data, empty, rd)
            require(occ == len(queue) <= 2, ("occupancy", context))
            require(valid == (len(queue) > int(pending is not None))
                    and is_empty == 1-valid, ("visibility", context))
            require(not valid or dout == queue[0], ("order/stability", context))
            remain = queue[int(rd and valid):]
            require(get == (not empty and len(remain) < 2), ("request", context))
            for word in ((0, 1) if get else (None,)):
                successor = (nxt, remain + ((word,) if get else ()), word)
                if successor not in seen:
                    seen.add(successor)
                    todo.append(successor)
                edges += 1
    print(f"PASS FWFT 1-bit sampled model: {len(seen)} reachable states, "
          f"{edges} transitions, 256 reset checks")


def main():
    repo = Path(__file__).resolve().parents[1]
    rtl = (repo / "rtl/fifo_fwft_adapter.v").read_text(encoding="utf-8")
    sensitive = "always @(posedge rclk or negedge rrst_n)"
    require(rtl.count(sensitive) == 1, "Review changed reset logic")
    with TemporaryDirectory() as work:
        src = Path(work) / "sampled.v"
        blif = Path(work) / "adapter.blif"
        src.write_text(rtl.replace(sensitive, "always @(posedge rclk)"), encoding="utf-8")
        run(["iverilog", "-g2005", "-tblif", "-s", "fifo_fwft_adapter",
             "-Pfifo_fwft_adapter.DATA_WIDTH=1", "-o", str(blif), str(src)], check=True)
        explore(load_netlist(blif))


if __name__ == "__main__":
    main()
