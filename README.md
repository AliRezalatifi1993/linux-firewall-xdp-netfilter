# Linux Firewall Performance Comparison: XDP/eBPF vs iptables vs nftables

[![Linux Firewall CI](https://github.com/AliRezalatifi1993/linux-firewall-xdp-netfilter/actions/workflows/ci.yml/badge.svg)](https://github.com/AliRezalatifi1993/linux-firewall-xdp-netfilter/actions/workflows/ci.yml)

A Linux network security and performance engineering project that implements **the same firewall policy three ways** (iptables, nftables and an XDP/eBPF program written in C), verifies that they behave identically, and measures what each one costs.

**Key findings**

- When **dropping** a SYN flood, XDP used **about 30% less packet-processing (softirq) CPU** than iptables or nftables.
- When **passing** bulk TCP traffic on a veth interface, XDP was **much slower**: 8.8 Gbps in generic mode and 2.8 Gbps in native mode, against about 17 Gbps with no firewall.
- iptables and nftables added **no measurable overhead** for allowed traffic.
- All **25 functional tests pass** for all three firewalls (`make test`).

## Technologies

Linux · C · eBPF · XDP · libbpf · Clang/LLVM · Netfilter · iptables · nftables · Bash · Python · iperf3 · hping3 · Make · GitHub Actions

## Architecture

Two Linux network namespaces connected by a virtual Ethernet (veth) pair, inside one Ubuntu VM. Only one firewall is active at a time.

```mermaid
flowchart LR
    C["fw-client<br/>10.10.10.1"] --> VC["veth-c"]
    VC --- VS["veth-s"]
    VS --> X["XDP hook<br/>(if enabled)"]
    X --> N["Netfilter INPUT<br/>iptables / nftables (if enabled)"]
    N --> S["fw-server<br/>10.10.10.2<br/>HTTP, UDP echo, iperf3"]
```

### Common filtering policy

| Traffic | Action |
|---|---|
| TCP destination port 8080 | Allow |
| TCP destination port 8081 | **Drop** |
| UDP destination port 9000 | **Drop** |
| UDP destination port 9001 | Allow |
| ICMP echo | Allow |
| Everything else | Allow |

## Features

- Same IPv4 TCP/UDP policy implemented in iptables, nftables and XDP (generic and native mode)
- Isolated, reproducible lab built from network namespaces (`make setup` / `make clean`)
- One-command firewall switching (`make iptables`, `make nftables`, `make xdp`, `make xdp-native`, `make baseline`)
- Automated functional tests for every firewall, including a check that connectivity is restored afterwards
- Benchmark script with warm-up runs, failed-run detection and selectable modes
- Python analysis that produces `summary.csv` and charts
- GitHub Actions CI: compiles the BPF program, checks Bash syntax, runs ShellCheck and validates Python

## Getting Started

Requirements: Ubuntu Linux, Clang, LLVM, libbpf, iproute2, iptables, nftables, Python 3, iperf3 (and hping3 + sysstat for the flood test).

```bash
make setup
make build
```

In a second terminal, start the test services (HTTP on 8080/8081, UDP echo on 9000/9001):

```bash
make services
```

Run the functional tests:

```bash
make test
```

## Benchmarking

The benchmark script starts and stops its own iperf3 server.

```bash
make benchmark                          # none, iptables, nftables, xdp
MODES="xdp-native" make benchmark       # one or more selected modes
DURATION=3 REPEAT=1 make benchmark      # quick check
make plot                               # summary.csv + charts for the newest run
python3 benchmarks/plot_combined.py     # combined summary + charts for the published results
```

## Results

Environment: Ubuntu VM, Linux 7.0 kernel, veth pair between two namespaces, iperf3 3.20. 5 runs × 15 s per configuration after a 3 s warm-up. Raw data, kernel, CPU and tool versions are in [`benchmarks/results/`](benchmarks/results/) (see its README for what each folder contains).

### 1. Allowed traffic (iperf3 on port 5201, allowed by every firewall)

| Firewall | TCP throughput (Gbps, mean ± sd) | UDP loss at 100 Mbit/s (%) | Ping RTT (ms) |
|---|---|---|---|
| none (baseline) | 16.97 ± 0.60 | 0.007 | 0.066 |
| iptables | 17.34 ± 0.31 | 0.000 | 0.065 |
| nftables | 15.41 ± 2.74 | 0.001 | 0.073 |
| XDP generic | 8.76 ± 1.14 | 0.117 | 0.077 |
| XDP native | 2.84 ± 0.03 | 0.000 | 0.076 |

![TCP throughput](benchmarks/results/combined/throughput.png)

<details>
<summary>UDP loss and latency charts</summary>

![UDP packet loss](benchmarks/results/combined/packet-loss.png)
![Latency](benchmarks/results/combined/latency.png)

</details>

- **iptables and nftables** add no measurable overhead for allowed traffic; the differences are within run-to-run variation (one slow nftables run explains its larger deviation).
- **Generic XDP roughly halves bulk TCP throughput on veth.** In generic mode the kernel must make large GSO/GRO packets (up to 64 KB) linear before the XDP program can read them, which adds copying for every packet, even packets that are passed.
- **Native XDP on veth is even slower for bulk TCP** (about 6× below the baseline; a second run gave 2.65 Gbps). With a native program attached, veth uses its own XDP receive path: large packets are copied into page-based buffers or split into MTU-sized frames and processed one by one. On a physical NIC with a native XDP driver the result would be very different; this is a veth-specific effect.
- Latency and UDP loss at 100 Mbit/s are almost identical in all configurations.

### 2. Dropped traffic (SYN flood to blocked TCP port 8081)

`hping3 --flood -S -p 8081` from the client namespace for 25 s; CPU measured with `mpstat` over 20 s ([raw output](benchmarks/results/syn-flood/flood_results.txt)).

![SYN flood softirq CPU](benchmarks/results/combined/syn-flood-cpu.png)

| Firewall | %soft (packet processing) | %sys | %idle |
|---|---|---|---|
| none (SYNs reach the TCP stack) | 17.68 | 8.24 | 71.44 |
| iptables | 6.28 | 17.50 | 71.91 |
| nftables | 6.67 | 17.02 | 72.16 |
| XDP generic | 4.35 | 18.66 | 72.41 |
| XDP native | 4.80 | 18.55 | 72.10 |

- Without a firewall the kernel answers every SYN, so packet processing is highest.
- Dropping the flood at the XDP hook used **about 30% less softirq CPU than iptables or nftables**, because packets are discarded before they reach the Netfilter INPUT hook.
- Native and generic XDP perform similarly here: on veth, packets arrive from the peer as socket buffers in both modes, so native mode's main advantage (no socket-buffer allocation) does not apply as it would on a physical NIC.
- %idle is about the same in all modes, so the single-threaded hping3 sender, not the receiver, limited the packet rate. The numbers compare the firewalls at the same offered load; they are not maximum-load measurements.

## Lessons Learned

- **Bug found and fixed:** `ip link set dev veth-s xdp off` did not detach a program attached in generic mode, because veth also supports native XDP. The program stayed attached after "reset", which broke the baseline test and stopped the benchmark before the XDP runs. The reset now runs `xdpgeneric off` and `xdpdrv off`.
- **"XDP is faster" depends on the workload and the interface.** It is cheaper for dropping traffic early, but on veth both generic and native XDP are much slower for passing large TCP flows.
- **Benchmarks need guard rails.** A warm-up run and an automatic check for failed iperf3 runs removed an earlier outlier (a 0 Gbps baseline run).

## Limitations

- The XDP program handles untagged, unfragmented IPv4 traffic; other traffic is passed.
- Single VM with virtual interfaces; results do not represent physical NIC line rate.
- The flood test is one run per mode and sender-limited.

This project is intended for educational and experimental purposes, not production deployment.

## Possible Next Steps

- Multi-buffer XDP (`SEC("xdp.frags")`) to handle large packets without copying them into one buffer
- BPF-map-based dynamic IP blacklisting and per-CPU packet/byte counters
- Ruleset scalability experiments (10 / 100 / 1,000 rules) using `benchmarks/generate_ips.py`
- Repeating the flood test 3–5 times and recording packets per second

## Cleanup

```bash
make clean
```

## Technical Documentation

- [Performance Analysis](docs/performance-analysis.md)
