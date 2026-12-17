"""Combine benchmark runs into one summary and one set of charts.

Usage (from the repository root):

    python3 benchmarks/plot_combined.py

Reads:
    benchmarks/results/allowed-traffic/   none, iptables, nftables, xdp
    benchmarks/results/xdp-native/        xdp-native
    benchmarks/results/syn-flood/flood_results.txt

Writes to benchmarks/results/combined/:
    summary.csv, throughput.png, packet-loss.png, latency.png, syn-flood-cpu.png
"""

import csv
import json
import re
import statistics
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")

import matplotlib.pyplot as plt

RESULTS = Path(__file__).parent / "results"
RUN_FOLDERS = [RESULTS / "allowed-traffic", RESULTS / "xdp-native"]
FLOOD_FILE = RESULTS / "syn-flood" / "flood_results.txt"
OUT = RESULTS / "combined"

ORDER = ["none", "iptables", "nftables", "xdp", "xdp-native"]
LABELS = {
    "none": "none\n(baseline)",
    "iptables": "iptables",
    "nftables": "nftables",
    "xdp": "XDP\ngeneric",
    "xdp-native": "XDP\nnative",
}
COLORS = {
    "none": "#8c8c8c",
    "iptables": "#4c72b0",
    "nftables": "#55a868",
    "xdp": "#dd8452",
    "xdp-native": "#c44e52",
}

metrics = {"tcp_gbps": {}, "udp_loss": {}, "latency_ms": {}}


def add(metric, mode, value):
    metrics[metric].setdefault(mode, []).append(value)


def read_runs(folder):
    if not folder.is_dir():
        sys.exit(f"Missing results folder: {folder}")

    for file in sorted(folder.glob("*_tcp_*.json")):
        mode = file.name.split("_tcp_")[0]
        data = json.loads(file.read_text())
        if "error" in data:
            raise RuntimeError(f"{file}: {data['error']}")
        add("tcp_gbps", mode, data["end"]["sum_received"]["bits_per_second"] / 1e9)

    for file in sorted(folder.glob("*_udp_*.json")):
        mode = file.name.split("_udp_")[0]
        data = json.loads(file.read_text())
        if "error" in data:
            raise RuntimeError(f"{file}: {data['error']}")
        end = data["end"]
        summary = end.get("sum_received", end.get("sum", {}))
        add("udp_loss", mode, summary["lost_percent"])

    for file in sorted(folder.glob("*_ping_*.txt")):
        mode = file.name.split("_ping_")[0]
        match = re.search(r"=\s*([\d.]+)/([\d.]+)/([\d.]+)/([\d.]+)\s*ms", file.read_text())
        if match:
            add("latency_ms", mode, float(match.group(2)))


def mean_sd(values):
    sd = statistics.stdev(values) if len(values) > 1 else 0.0
    return statistics.mean(values), sd


def bar_chart(modes, means, errors, title, ylabel, filename, fmt):
    fig, ax = plt.subplots(figsize=(9, 5))
    bars = ax.bar(
        [LABELS[m] for m in modes],
        means,
        yerr=errors,
        capsize=5,
        color=[COLORS[m] for m in modes],
    )
    tops = [m + (e or 0) for m, e in zip(means, errors or [0] * len(means))]
    for bar, value, top in zip(bars, means, tops):
        ax.annotate(
            fmt.format(value),
            (bar.get_x() + bar.get_width() / 2, top),
            xytext=(0, 4),
            textcoords="offset points",
            ha="center",
            va="bottom",
            fontsize=9,
        )
    ax.set_ylim(0, max(tops) * 1.12)
    ax.set_title(title)
    ax.set_ylabel(ylabel)
    ax.grid(axis="y", alpha=0.25)
    ax.set_axisbelow(True)
    fig.tight_layout()
    fig.savefig(OUT / filename, dpi=200)
    plt.close(fig)


def plot_metric(metric, title, ylabel, filename, fmt):
    modes = [m for m in ORDER if m in metrics[metric]]
    stats = [mean_sd(metrics[metric][m]) for m in modes]
    bar_chart(modes, [s[0] for s in stats], [s[1] for s in stats], title, ylabel, filename, fmt)


def read_flood():
    """Parse mpstat 'Average:' lines written after '== <mode>' headers."""
    if not FLOOD_FILE.exists():
        print(f"No flood results at {FLOOD_FILE}; skipping flood chart")
        return {}
    flood = {}
    mode = None
    for line in FLOOD_FILE.read_text().splitlines():
        if line.startswith("=="):
            mode = line[2:].strip()
        elif line.startswith("Average:") and mode:
            cols = line.split()
            # Average: all %usr %nice %sys %iowait %irq %soft %steal %guest %gnice %idle
            flood[mode] = {
                "sys": float(cols[4]),
                "soft": float(cols[7]),
                "idle": float(cols[-1]),
            }
    return flood


def main():
    OUT.mkdir(parents=True, exist_ok=True)

    for folder in RUN_FOLDERS:
        read_runs(folder)

    plot_metric("tcp_gbps", "TCP throughput, allowed traffic (mean ± sd, 5 runs)",
                "Throughput (Gbps)", "throughput.png", "{:.1f}")
    plot_metric("udp_loss", "UDP packet loss at 100 Mbit/s (mean ± sd, 5 runs)",
                "Packet loss (%)", "packet-loss.png", "{:.3f}")
    plot_metric("latency_ms", "Ping round-trip time (mean ± sd, 5 runs)",
                "RTT (ms)", "latency.png", "{:.3f}")

    flood = read_flood()
    if flood:
        modes = [m for m in ORDER if m in flood]
        bar_chart(modes, [flood[m]["soft"] for m in modes], None,
                  "Softirq CPU while handling a SYN flood to a blocked port",
                  "%soft (packet processing)", "syn-flood-cpu.png", "{:.2f}")

    with (OUT / "summary.csv").open("w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["metric", "firewall", "samples", "mean", "median", "standard_deviation"])
        for metric, by_mode in metrics.items():
            for mode in [m for m in ORDER if m in by_mode]:
                values = by_mode[mode]
                mean, sd = mean_sd(values)
                writer.writerow([metric, mode, len(values), round(mean, 4),
                                 round(statistics.median(values), 4), round(sd, 4)])
        for mode in [m for m in ORDER if m in flood]:
            writer.writerow(["flood_softirq_percent", mode, 1, flood[mode]["soft"],
                             flood[mode]["soft"], 0])

    print(f"Combined analysis saved in {OUT}")


if __name__ == "__main__":
    main()
