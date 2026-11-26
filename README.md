# Linux Firewall Performance Comparison

A Linux network security and performance engineering project comparing traditional Netfilter-based packet filtering with programmable XDP/eBPF firewalls.

## Project Overview

This project implements three firewall solutions within an isolated Linux virtual networking environment:

- iptables
- nftables
- XDP/eBPF

The objective is to investigate functional behavior, packet-processing architecture, performance, resource utilization and ruleset scalability.

## Technologies

Linux · C · eBPF · XDP · Netfilter · iptables · nftables · libbpf · LLVM · Python · Bash · Make · GitHub Actions

## Architecture

The laboratory consists of two Linux network namespaces connected through a virtual Ethernet pair.

- Client: 10.10.10.1
- Server: 10.10.10.2
- Firewall interface: veth-s
- Traffic generation: iperf3, HTTP and UDP applications

## Features

- IPv4 TCP and UDP packet filtering
- Automated firewall switching
- Isolated network laboratory
- Automated functional testing
- Reproducible performance benchmarking
- Python-based result analysis
- Continuous integration

## Advanced Features — Planned

- Dynamic BPF-map-based IP blacklisting
- Runtime firewall management CLI
- Per-CPU packet and byte counters
- CIDR filtering
- Ruleset scalability experiments

## Getting Started

Requirements: Ubuntu Linux, Clang, LLVM, libbpf, iproute2, iptables, nftables and Python.

```bash
make setup
make build
```

In a second terminal:

```bash
make services
```

Run the functional tests:

```bash
make test
```

## Benchmarking

Start iperf3 inside the server namespace:

```bash
sudo ip netns exec fw-server iperf3 -s
```

Run the benchmarks:

```bash
make benchmark
make plot
```

## Results

Benchmark results, charts, kernel configuration, experimental methodology and performance analysis will be added after measurement.

## Limitations

The initial XDP implementation supports ordinary untagged, unfragmented IPv4 traffic. The laboratory uses virtual Ethernet interfaces inside a virtual machine and does not represent physical NIC line-rate performance.

This project is intended for educational and experimental purposes, not production deployment.

## Cleanup

```bash
make clean
```
## Technical Documentation

- [Performance Analysis](docs/performance-analysis.md)
