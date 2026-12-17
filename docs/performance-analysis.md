# Linux Firewall Performance Analysis

**Project:** Linux Firewall — XDP vs iptables vs nftables  
**Author:** [AliRezalatifi1993](https://github.com/AliRezalatifi1993)  
**Report status:** Experimental report — results measured on 17 December 2026

## 1. Introduction

Linux provides several mechanisms for filtering network traffic. This project compares iptables, nftables and the Express Data Path (XDP) using equivalent filtering rules in an isolated Linux laboratory. The aim is to understand where each implementation executes, verify its functional behavior, and evaluate its performance using reproducible experiments.

The main research questions are:

- Do the three implementations enforce the same policy for the defined traffic scope?
- How do they affect TCP throughput, UDP packet loss and round-trip latency relative to an unfiltered baseline?
- How do XDP execution mode, filtering position and ruleset size influence performance?
- What are the practical trade-offs between early programmable filtering and conventional Netfilter-based filtering?

## 2. Technical background

| Technology | Mechanism | Filtering location in this experiment | Key characteristics |
|---|---|---|---|
| iptables-legacy | Netfilter / xtables | IPv4 INPUT chain | Sequential rules, connection tracking integration, built-in packet and byte counters |
| nftables | Netfilter / nf_tables | IPv4 input hook | Native ruleset language, sets, maps and counters |
| XDP generic | eBPF | Receive path after socket-buffer creation | Programmable filtering without requiring native driver support |
| XDP native (optional) | eBPF | Driver receive path, before socket-buffer allocation | Earlier packet filtering when supported by the interface and driver |

An `iptables` command reporting `(nf_tables)` uses the nftables backend. If the legacy backend is unavailable, the experiment must label this configuration `iptables-nft`, not `iptables-legacy`.

The early execution of native XDP can reduce processing for packets that are dropped. Generic XDP does not provide the same driver-level advantage. An nftables ingress-hook experiment would provide a useful additional comparison, but is not part of the initial INPUT-hook experiment.

## 3. Laboratory architecture

The laboratory uses two Linux network namespaces connected through a virtual Ethernet pair within one Ubuntu virtual machine.

```mermaid
flowchart TD
    C["fw-client: 10.10.10.1/24"] --> VC["veth-c"]
    VC --- VS["veth-s"]
    VS --> X["XDP hook, if enabled"]
    X --> N["Linux IP stack / Netfilter INPUT, if enabled"]
    N --> S["fw-server: 10.10.10.2/24"]
    S --> A["HTTP, UDP echo and iperf3 services"]
```

Only one test firewall is enabled at a time. The baseline uses no project filtering rules. The isolated topology avoids modifying the host VM's normal firewall or network interfaces.

### Common filtering policy

| Traffic | Expected action |
|---|---|
| TCP destination port 8080 | Allow |
| TCP destination port 8081 | Drop |
| UDP destination port 9000 | Drop |
| UDP destination port 9001 | Allow |
| ICMP echo | Allow |
| Other supported traffic | Allow |

The initial equivalence claim is limited to valid, untagged, unfragmented IPv4 traffic destined for the server namespace. The XDP prototype is not a production firewall and is not equivalent to a stateful Netfilter ruleset for all traffic.

## 4. Implementation

### 4.1 iptables

The iptables configuration uses two INPUT-chain drop rules matching TCP destination port 8081 and UDP destination port 9000, with a default ACCEPT policy. Rule counters are inspected using `iptables-legacy -L -n -v` (or the selected iptables backend).

### 4.2 nftables

The nftables implementation uses an IPv4 table named `firewall_lab` and an input base chain with priority 0 and an accept policy. Two rules match the same destination ports and include counters before the drop verdict. Named sets are a planned scalability comparison if they have not yet been implemented.

### 4.3 XDP/eBPF

The XDP program is written in C and compiled into an ELF object using Clang/LLVM. It parses Ethernet and IPv4 headers, validates packet-access boundaries, checks the IPv4 header length and protocol, and inspects TCP or UDP destination ports using network byte order. Matching packets return `XDP_DROP`; other packets return `XDP_PASS`.

The initial implementation passes unsupported or incomplete headers and fragmented IPv4 traffic. This behavior is a deliberate laboratory simplification, not a secure default for production use. BPF-map-based dynamic filtering and per-CPU counters are extensions and should only be reported as implemented once verified.

### 4.4 Automation

The Bash scripts manage namespace setup, cleanup and firewall switching. Python HTTP and UDP echo services support functional testing. A Makefile provides common commands for compilation, testing and benchmarking. GitHub Actions is intended to validate compilation and source-code checks; its status must be confirmed after the first repository push.

## 5. Experimental methodology

### 5.1 Environment

Recorded from the files in `benchmarks/results/allowed-traffic/` and `benchmarks/results/xdp-native/`.

| Parameter | Actual configuration |
|---|---|
| Operating system / kernel | Ubuntu, Linux 7.0.0-44-generic (x86_64) |
| Hypervisor / VM | VMware virtual machine |
| vCPUs and RAM | 4 vCPUs (host CPU AMD Ryzen 5 4500U), 3.3 GiB RAM |
| iptables backend and version | iptables v1.8.11 (legacy backend) |
| nftables version | nftables v1.1.6 |
| Clang / LLVM version | Ubuntu package version (not recorded in this run) |
| iperf3 version | iperf 3.20 |
| XDP attachment mode(s) | Generic (`xdpgeneric`) and native (`xdp`) on `veth-s`, each verified with `ip -details link show` |
| Interface offloads | Default veth settings (GSO/GRO enabled, max size 65,536 bytes); not changed between runs |
| BPF JIT status | Enabled — the attached program is reported as `jited` |

### 5.2 Experiment configurations

1. Baseline: no project firewall.
2. iptables (legacy backend).
3. nftables input-hook filtering.
4. Generic XDP.
5. Native XDP on veth (attachment verified; measured in a separate run with the same settings).
6. SYN flood against blocked TCP port 8081, for all five configurations (Section 7.3).

### 5.3 Workload and repetitions

The current `benchmarks/benchmark.sh` runs five trials per configuration. Each trial includes:

- TCP throughput: iperf3, 15 seconds, default server port 5201.
- UDP packet loss: iperf3, 15 seconds, 100 Mbit/s offered rate, 512-byte UDP payload, default server port 5201.
- ICMP round-trip time: 30 pings, 0.1-second interval.
- A 3-second warm-up before each configuration and two-second pauses between workloads.
- The script fails a run if iperf3 reports an error or no bitrate, so failed runs cannot enter the averages.

Port 5201 is permitted by the common policy. These measurements therefore evaluate allowed-traffic behavior, not maximum packet-drop capacity. The 100 Mbit/s UDP target is a fixed offered load, not a measurement of maximum UDP throughput.

The script executes configurations in a fixed order. For stronger reproducibility, repeat with interleaved or randomized configurations, identical warm-up periods, stable VM resources and controlled background workload. Record offload settings and use the same settings throughout each comparison.

### 5.4 Metrics and analysis

| Metric | Measurement | Interpretation |
|---|---|---|
| TCP throughput (Gbps) | iperf3 receiver bitrate | Delivered application data rate |
| UDP packet loss (%) | iperf3 receiver summary | Loss under the specified offered load |
| Mean RTT (ms) | ping summary | End-to-end round-trip latency, not firewall-only latency |
| iperf3 client CPU (%) | iperf3 host CPU statistics | Client process CPU use, not firewall-only CPU cost |
| VM-wide CPU (optional) | mpstat / perf | System-level activity during controlled workloads |
| Dropped packet rate (planned) | Controlled traffic and firewall/receiver counters | Drop effectiveness and capacity |

Report the mean, median and sample standard deviation over repeated trials. Standard deviation describes run-to-run variation; it is not a confidence interval. Save raw JSON and ping output alongside the generated summary CSV and charts.

Relative throughput change (%) = 100 × (firewall throughput − baseline throughput) / baseline throughput.

For packet loss, use percentage-point differences when comparing percentages. Do not compare CPU statistics from different measurement scopes as though they were equivalent.

## 6. Functional verification

Run `make services` in a separate terminal, then `make test` from the project root.

The initial suite contains 25 checks: five baseline checks, five checks per firewall for three implementations, and five checks after restoring connectivity. Native XDP is not covered by the default suite unless added explicitly.

| Test | Baseline | iptables | nftables | XDP generic |
|---|---|---|---|---|
| TCP 8080 | Allow | Allow | Allow | Allow |
| TCP 8081 | Allow | Drop | Drop | Drop |
| UDP 9000 | Allow | Drop | Drop | Drop |
| UDP 9001 | Allow | Allow | Allow | Allow |
| ICMP | Allow | Allow | Allow | Allow |

Recorded result of `make test`:

- Passed: 25 / 25
- Failed: 0
- Connectivity restored after detachment: yes (all five restore checks passed)
- Observed rule or packet counters: not recorded
- Test date and Git commit: 17 December 2026, after commit `c8d9460` (generic XDP detach fix)

The first run of the suite exposed a bug: `ip link set dev veth-s xdp off` did not remove a program attached in generic mode, so the XDP program stayed active after the XDP tests. `reset_firewalls()` in `lab/firewall.sh` now detaches with `xdpgeneric off` and `xdpdrv off`.

## 7. Performance results

Run the following from the repository root, with the lab set up and an iperf3 server running inside `fw-server`:

```bash
make benchmark
make plot
```

Native XDP was measured in a separate run:

```bash
MODES="xdp-native" make benchmark
make plot
python3 benchmarks/plot_combined.py   # combined summary and charts for all five configurations
```

Values below come from `benchmarks/results/combined/summary.csv` (5 runs × 15 s per configuration; mean, with sample standard deviation for TCP).

| Configuration | TCP mean (Gbps) | TCP SD | UDP loss mean (%) | RTT mean (ms) | iperf3 client CPU mean (%) |
|---|---:|---:|---:|---:|---:|
| Baseline | 16.97 | 0.60 | 0.007 | 0.066 | 99.2 |
| iptables | 17.34 | 0.31 | 0.000 | 0.065 | 99.2 |
| nftables | 15.41 | 2.74 | 0.001 | 0.073 | 97.8 |
| Generic XDP | 8.76 | 1.14 | 0.117 | 0.077 | 99.1 |
| Native XDP | 2.84 | 0.03 | 0.000 | 0.076 | 99.4 |

A second native XDP run (archived in `benchmarks/results/archive/xdp-native-run2/`) measured 2.65 ± 0.17 Gbps, consistent with the result above.

### 7.1 Figures

![TCP throughput](../benchmarks/results/combined/throughput.png)

![UDP packet loss](../benchmarks/results/combined/packet-loss.png)

![Latency](../benchmarks/results/combined/latency.png)

The iperf3 client CPU chart is not shown: it stays at about 99% in every configuration because it measures the sending process, not the firewall.

### 7.2 Interpretation

- **Highest measured TCP throughput:** iptables, 17.34 Gbps. This is within run-to-run variation of the baseline (16.97 ± 0.60 Gbps), so iptables adds no measurable cost for allowed traffic.
- **Relative throughput change from baseline:** iptables +2.2%, nftables −9.2%, generic XDP −48.4%, native XDP −83.3%.
- **Lowest observed RTT:** iptables, 0.065 ms. All RTTs are between 0.065 and 0.077 ms; the differences are close to the run-to-run variation.
- **Packet loss at 100 Mbit/s UDP:** practically zero for all configurations except generic XDP (mean 0.117%, mostly from a single run).
- **Run-to-run variability:** nftables showed the largest spread (SD 2.74 Gbps; median 16.65 Gbps), most likely caused by VM scheduling on shared vCPUs rather than by the ruleset. Native XDP was the most stable (SD 0.03 Gbps).

**Why XDP is slower here.** On a veth pair, the kernel passes large GSO packets (up to 64 KB) between namespaces. Generic XDP must linearize each packet before the program runs, and native XDP on veth copies or splits packets into page-sized buffers and loses the GSO batching. Both reduce TCP throughput sharply. This is a property of XDP on virtual interfaces, not of the filtering logic; on a physical NIC with driver support, native XDP runs before any packet buffer is allocated.

### 7.3 SYN flood against a blocked port

`hping3 --flood -S -p 8081` was run from the client namespace for 25 s while `mpstat` recorded VM-wide CPU use for 20 s (raw output: `benchmarks/results/syn-flood/flood_results.txt`).

| Configuration | %softirq | %sys | %usr | %idle |
|---|---:|---:|---:|---:|
| Baseline (port reachable) | 17.68 | 8.24 | 2.62 | 71.44 |
| iptables | 6.28 | 17.50 | 4.31 | 71.91 |
| nftables | 6.67 | 17.02 | 4.15 | 72.16 |
| Generic XDP | 4.35 | 18.66 | 4.59 | 72.41 |
| Native XDP | 4.80 | 18.55 | 4.54 | 72.10 |

![SYN flood softirq CPU](../benchmarks/results/combined/syn-flood-cpu.png)

Dropping the flood in XDP used about 30% less softirq CPU than dropping it in Netfilter (4.35–4.80% versus 6.28–6.67%), because the packets are discarded before they reach the IP stack. Without a firewall, the kernel answers every SYN with a RST, which explains the highest softirq value. Idle CPU stayed at about 72% in all cases, which shows that `hping3` (one sender process) limited the packet rate; the flood did not saturate the VM. This was one 20-second measurement per configuration, so small differences, such as generic versus native XDP, should not be over-interpreted.

Do not infer that XDP is universally faster or slower from these results: they come from a single VM with veth interfaces.

## 8. Ruleset scalability — planned extension

Compare sequential iptables rules, iptables with ipset, sequential nftables rules, nftables sets and an XDP BPF hash map. Use identical logical IP blacklists containing 10, 100, 1,000 and 10,000 entries. Increase the BPF map capacity to accommodate the largest experiment.

Evaluate nonmatching source addresses and matching source addresses. For sequential rules, compare early, middle and late matches. Use controlled offered traffic and measure receiver delivery or firewall drop counters, depending on the policy. Record rule loading time separately from steady-state packet processing.

This extension requires dedicated rule-population scripts, a verified map-based XDP implementation and a controlled workload. It is not automatically executed by the current throughput benchmark.

## 9. Discussion

Native XDP is expected to be particularly useful for early stateless filtering because dropped packets can avoid later kernel processing. Generic XDP runs later than native XDP and therefore may show different results. Netfilter provides broader firewall functionality, including connection tracking and NAT, which this simplified XDP implementation does not reproduce.

For large address collections, the choice of data structure matters. Sequential rules may require multiple comparisons, whereas ipset, nftables sets and BPF hash maps can use more efficient membership lookups. The actual performance depends on implementation, rule placement, packet mix, cache behavior and the kernel environment.

The measured results should be interpreted against these architectural expectations, not used to assume them in advance. XDP and nftables may be complementary in a real deployment: early stateless filtering at XDP followed by more comprehensive policy enforcement through Netfilter.

## 10. Limitations

- Both endpoints share the same VM and virtual CPU resources; the results are not physical NIC line-rate measurements.
- Virtual Ethernet interfaces, offloads and VM scheduling may affect measured throughput and packet processing.
- Generic and native XDP are distinct execution modes and must be reported separately.
- The initial filtering policy is stateless and limited to ordinary IPv4 traffic; VLANs, IPv6, malformed headers, fragments and stateful filtering are outside its equivalence claim.
- Netfilter INPUT and XDP execute at different points and can observe different packet representations.
- The current automated throughput workload exercises allowed traffic; drop-capacity and large-ruleset experiments are separate.
- iperf3 process CPU and ping RTT do not directly isolate the firewall's kernel CPU time or per-packet processing latency.
- Compilation and static CI checks do not prove verifier acceptance or runtime correctness.

## 11. Conclusion

The project provides a reproducible framework for comparing traditional Linux firewall rules with a programmable XDP/eBPF implementation. The functional test suite defines a common policy, while the benchmark and analysis scripts enable repeatable measurements. In this environment, iptables and nftables handled allowed traffic at baseline speed, while XDP reduced TCP throughput on veth (generic 8.76 Gbps, native 2.84 Gbps) because of how veth handles large GSO packets in XDP mode. For blocked traffic under a SYN flood, XDP dropped packets with about 30% less softirq CPU than Netfilter. XDP is therefore most useful as an early drop layer for unwanted traffic, while Netfilter remains the better choice for general policy on virtual interfaces. A repetition on a physical NIC with native XDP driver support is needed to confirm how far these results apply outside a VM.

## 12. Future work

- Dynamic BPF-map-based IP and port rules, per-CPU statistics and a management CLI.
- IPv6, VLAN and fragmentation handling with additional regression tests.
- nftables ingress-hook and ruleset scalability experiments.
- Controlled drop-capacity measurement and more precise kernel CPU profiling.
- Native XDP on a supported physical NIC, if available.
- Multi-buffer XDP (`xdp.frags`) to keep GSO packets intact on veth.
- Repeated SYN-flood measurements with several sender processes to reach CPU saturation.
- Prometheus/Grafana monitoring and Kubernetes/bpfman integration as separate extensions.

## References

- [Linux kernel BPF documentation](https://docs.kernel.org/bpf/)
- [XDP program type documentation](https://docs.ebpf.io/linux/program-type/BPF_PROG_TYPE_XDP/)
- [XDP tutorial](https://github.com/xdp-project/xdp-tutorial)
- [Netfilter hooks](https://wiki.nftables.org/wiki-nftables/index.php/Netfilter_hooks)
- [iptables manual](https://man7.org/linux/man-pages/man8/iptables.8.html)
- [ip-link manual](https://man7.org/linux/man-pages/man8/ip-link.8.html)
- [iperf3 documentation](https://software.es.net/iperf/invoking.html)
