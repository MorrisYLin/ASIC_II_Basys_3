#!/usr/bin/env python3
"""Error-rate vs frequency plots from lockstep_sweep CSV files.

usage: plot_lockstep.py out.png results1.csv [results2.csv ...]
One panel per quadrant, one curve per core voltage, all on shared axes. Error rate is
(mismatches + timeouts) / vectors; zero-error points are drawn at 3/N (95% upper limit, as the report template asks)
so the log axis stays readable.
"""
import csv, sys, collections
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

out, files = sys.argv[1], sys.argv[2:]
rows = []
for f in files:
    rows += list(csv.DictReader(open(f)))
quads = sorted({r["quadrant"] for r in rows})
fig, axs = plt.subplots(1, len(quads), figsize=(5 * len(quads), 4), sharey=True, squeeze=False)
for ax, q in zip(axs[0], quads):
    by_v = collections.defaultdict(list)
    for r in rows:
        if r["quadrant"] == q:
            by_v[float(r["vcore_V"])].append(r)
    for v in sorted(by_v, reverse=True):
        pts = sorted(by_v[v], key=lambda r: float(r["freq_set_MHz"]))
        x = [float(r["freq_set_MHz"]) for r in pts]
        y = [(float(r["error_rate"]) if float(r["error_rate"]) > 0 else 3.0 / float(r["vectors"])) for r in pts]
        ax.semilogy(x, y, "o-", label=f"{v:.2f} V")
    ax.set_title(q)
    ax.set_xlabel("AES clock (MHz)")
    ax.grid(True, which="both", alpha=0.3)
    ax.legend()
axs[0][0].set_ylabel("error rate (fails / vectors)")
fig.tight_layout()
fig.savefig(out, dpi=150)
print("wrote", out)
