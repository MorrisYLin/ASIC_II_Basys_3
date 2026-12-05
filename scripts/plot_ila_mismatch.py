#!/usr/bin/env python3
"""Plots an ILA capture CSV (from ila_capture_mismatch.tcl) around the trigger.
usage: plot_ila_mismatch.py capture.csv out.png [core_MHz] [ila_MHz]"""
import csv, sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

src, out = sys.argv[1], sys.argv[2]
core = sys.argv[3] if len(sys.argv) > 3 else "?"
ila_mhz = float(sys.argv[4]) if len(sys.argv) > 4 else 200.0
r = list(csv.reader(open(src)))
h, rows = r[0], r[1:]
ci, ca = h.index("ila_chip[10:0]"), h.index("ila_auto[41:0]")
bits = lambda v, n: [int(c) for c in format(int(v, 16), f"0{n}b")[::-1]]
t0 = next(i for i, x in enumerate(rows) if x[2] == "1")
lo, hi = t0 - 400, t0 + 400
ns = 1000.0 / ila_mhz
ts = [(i - t0) * ns for i in range(lo, hi)]
chip = [bits(rows[i][ci], 11) for i in range(lo, hi)]
aut = [bits(rows[i][ca], 42) for i in range(lo, hi)]
# ila_chip = {Dvld,Kvld,BSY,Drdy,Krdy,chip_clk_mon,RSTn,s_out,s_in,s_update,s_clk}
sig = [("s_clk", [c[0] for c in chip]), ("s_update", [c[1] for c in chip]),
       ("s_in", [c[2] for c in chip]), ("s_out (chip)", [c[3] for c in chip]),
       ("RSTn", [c[4] for c in chip]), ("Krdy", [c[6] for c in chip]),
       ("Drdy", [c[7] for c in chip]), ("Dvld", [c[10] for c in chip]),
       ("mism_pulse", [a[0] for a in aut]), ("lockstep state", [sum(a[8 + k] << k for k in range(4)) for a in aut]),
       ("vector #", [sum(a[12 + k] << k for k in range(8)) for a in aut]),
       ("differing bytes", [sum(a[20 + k] for k in range(16)) for a in aut])]
fig, axs = plt.subplots(len(sig), 1, figsize=(9, 9), sharex=True)
for ax, (n, v) in zip(axs, sig):
    ax.step(ts, v, where="post")
    ax.set_ylabel(n, rotation=0, ha="right", va="center", fontsize=8)
    ax.set_yticks([])
    if max(v) > 1:
        ax.text(ts[-1], max(v), f" max {max(v)}", fontsize=7, va="top")
axs[-1].set_xlabel(f"time from trigger (ns), ILA {ila_mhz:.0f} MHz, core {core} MHz")
axs[0].set_title("Lockstep mismatch caught: ILA triggered on mism_pulse")
fig.tight_layout()
fig.savefig(out, dpi=130)
print("wrote", out)
