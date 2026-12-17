# Benchmark results

| Folder | Contents |
|---|---|
| `allowed-traffic/` | Main benchmark, 17 Dec 2026: none, iptables, nftables, generic XDP. iperf3 TCP/UDP and ping, 5 runs × 15 s each, plus kernel, CPU and tool versions. |
| `xdp-native/` | Native XDP benchmark, 17 Dec 2026, same settings (5 runs × 15 s). |
| `syn-flood/` | `mpstat` CPU averages while `hping3` floods blocked TCP port 8081 (one 20 s measurement per mode). |
| `combined/` | `summary.csv` and charts that combine the three folders above. Created with `python3 benchmarks/plot_combined.py`. |
| `archive/` | Earlier runs kept for reference: the first benchmark from 26 Nov 2026 (before the XDP reset fix; no XDP results, one failed baseline run), a second native XDP run (2.65 Gbps, consistent with the published 2.84 Gbps) and the original `baseline.json`. |

The quick test run (`DURATION=3 REPEAT=1`) was not kept, because 1 run of 3 s is not a reliable measurement.
