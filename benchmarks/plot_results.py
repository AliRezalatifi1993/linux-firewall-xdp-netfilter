
import json
import statistics
import csv
import sys
import re

from pathlib import Path

import matplotlib

matplotlib.use("Agg")

import matplotlib.pyplot as plt


ROOT = Path(__file__).parent / "results"

if len(sys.argv) > 1:

    folder = Path(sys.argv[1])

else:

    folders = sorted(p for p in ROOT.iterdir() if p.is_dir())

    if not folders:
        sys.exit("No benchmark results found.")

    folder = folders[-1]


metrics = {
    "tcp_gbps": {},
    "udp_loss": {},
    "latency_ms": {},
    "iperf_cpu_percent": {}
}


def add(metric, mode, value):

    metrics[metric].setdefault(mode, []).append(value)


for file in sorted(folder.glob("*_tcp_*.json")):

    mode = file.name.split("_tcp_")[0]

    with file.open() as f:
        data = json.load(f)

    if "error" in data:
        raise RuntimeError(f"{file}: {data['error']}")

    throughput = data["end"]["sum_received"]["bits_per_second"]

    add("tcp_gbps", mode, throughput / 1e9)

    cpu = data["end"].get("cpu_utilization_percent", {})

    if "host_total" in cpu:
        add("iperf_cpu_percent", mode, cpu["host_total"])


for file in sorted(folder.glob("*_udp_*.json")):

    mode = file.name.split("_udp_")[0]

    with file.open() as f:
        data = json.load(f)

    if "error" in data:
        raise RuntimeError(f"{file}: {data['error']}")

    end = data["end"]

    summary = end.get("sum_received", end.get("sum", {}))

    if "lost_percent" not in summary:
        raise RuntimeError(f"No UDP loss metric in {file}")

    add("udp_loss", mode, summary["lost_percent"])


for file in sorted(folder.glob("*_ping_*.txt")):

    mode = file.name.split("_ping_")[0]

    content = file.read_text()

    match = re.search(
        r"=\s*([\d.]+)/([\d.]+)/([\d.]+)/([\d.]+)\s*ms",
        content
    )

    if match:
        add("latency_ms", mode, float(match.group(2)))


def plot(metric, title, ylabel, filename):

    values = metrics[metric]

    if not values:
        return

    modes = list(values.keys())

    means = [statistics.mean(values[m]) for m in modes]

    deviations = [
        statistics.stdev(values[m])
        if len(values[m]) > 1 else 0
        for m in modes
    ]

    plt.figure(figsize=(9, 5))

    plt.bar(
        modes,
        means,
        yerr=deviations,
        capsize=5
    )

    plt.title(title)
    plt.ylabel(ylabel)
    plt.grid(axis="y", alpha=0.25)
    plt.tight_layout()

    plt.savefig(folder / filename, dpi=200)
    plt.close()


plot(
    "tcp_gbps",
    "TCP Throughput Comparison",
    "Throughput (Gbps)",
    "throughput.png"
)

plot(
    "udp_loss",
    "UDP Packet Loss",
    "Packet loss (%)",
    "packet-loss.png"
)

plot(
    "latency_ms",
    "Round-Trip Latency",
    "RTT (ms)",
    "latency.png"
)

plot(
    "iperf_cpu_percent",
    "iperf3 Client CPU Utilization",
    "CPU utilization (%)",
    "iperf-cpu.png"
)


with (folder / "summary.csv").open("w", newline="") as f:

    writer = csv.writer(f)

    writer.writerow([
        "metric",
        "firewall",
        "samples",
        "mean",
        "median",
        "standard_deviation"
    ])

    for metric, modes in metrics.items():

        for mode, values in modes.items():

            writer.writerow([
                metric,
                mode,
                len(values),
                statistics.mean(values),
                statistics.median(values),
                statistics.stdev(values)
                if len(values) > 1 else 0
            ])


print(f"Analysis saved in {folder}")
