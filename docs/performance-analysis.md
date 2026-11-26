# Linux Firewall Performance Analysis

**Project:** Linux Firewall — XDP vs iptables vs nftables  
**Author:** [AliRezalatifi1993](https://github.com/AliRezalatifi1993)  
**Report status:** Experimental report — measured results pending entry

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

Record the actual configuration rather than substituting recommended specifications.

| Parameter | Actual configuration |
|---|---|
| Operating system / kernel | TBD — `cat /etc/os-release`, `uname -r` |
| Hypervisor / VM | TBD |
| vCPUs and RAM | TBD — `lscpu`, `free -h` |
| iptables backend and version | TBD — selected binary `--version` |
| nftables version | TBD — `nft --version` |
| Clang / LLVM version | TBD — `clang --version` |
| iperf3 version | TBD — `iperf3 --version` |
| XDP attachment mode(s) | TBD — `ip -n fw-server -details link show veth-s` |
| Interface offloads | TBD — `sudo ip netns exec fw-server ethtool -k veth-s` |
| BPF JIT status | TBD — kernel feature probe / available sysctl |

### 5.2 Experiment configurations

1. Baseline: no project firewall.
2. iptables using the explicitly recorded backend.
3. nftables input-hook filtering.
4. Generic XDP.
5. Native XDP, only if attachment succeeds and the mode is verified.

### 5.3 Workload and repetitions

The current `benchmarks/benchmark.sh` runs five trials per configuration. Each trial includes:

- TCP throughput: iperf3, 15 seconds, default server port 5201.
- UDP packet loss: iperf3, 15 seconds, 100 Mbit/s offered rate, 512-byte UDP payload, default server port 5201.
- ICMP round-trip time: 30 pings, 0.1-second interval.
- Two-second pauses between workloads.

Port 5201 is permitted by the common policy. These measurements therefore evaluate allowed-traffic behavior, not maximum packet-drop capacity. The 100 Mbit/s UDP target is a fixed offered load, not a measurement of maximum UDP throughput.

The initial script executes configurations in a fixed order. For stronger reproducibility, repeat with interleaved or randomized configurations, identical warm-up periods, stable VM resources and controlled background workload. Record offload settings and use the same settings throughout each comparison.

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

The table above describes **expected**, not recorded, behavior. Enter actual test output below after running the suite.

- Passed: TBD / 25
- Failed: TBD
- Connectivity restored after detachment: TBD
- Observed rule or packet counters: TBD
- Test date and Git commit: TBD

## 7. Performance results

Run the following from the repository root, with the lab set up and an iperf3 server running inside `fw-server`:

```bash
make benchmark
make plot
```

To include native XDP after compatibility has been verified:

```bash
INCLUDE_NATIVE=1 make benchmark
make plot
```

Use the actual values in `benchmarks/results/<run-id>/summary.csv` to populate the following table. No benchmark measurements have been supplied to this report.

| Configuration | TCP mean (Gbps) | TCP SD | UDP loss mean (%) | RTT mean (ms) | iperf3 client CPU mean (%) |
|---|---:|---:|---:|---:|---:|
| Baseline | TBD | TBD | TBD | TBD | TBD |
| iptables | TBD | TBD | TBD | TBD | TBD |
| nftables | TBD | TBD | TBD | TBD | TBD |
| Generic XDP | TBD | TBD | TBD | TBD | TBD |
| Native XDP (optional) | TBD | TBD | TBD | TBD | TBD |

### 7.1 Figures

After selecting a completed run, add the four generated charts using their actual relative paths. For example, from this document in `docs/`, the throughput chart path is `../benchmarks/results/<run-id>/throughput.png`.

- `throughput.png` — TCP throughput, mean and standard deviation.
- `packet-loss.png` — UDP packet loss, mean and standard deviation.
- `latency.png` — mean RTT across repeated trials.
- `iperf-cpu.png` — iperf3 client CPU utilization.

### 7.2 Interpretation (complete after measurement)

- Highest measured TCP throughput: TBD.
- Relative throughput change from baseline: TBD.
- Lowest observed RTT: TBD.
- Packet loss at the fixed UDP offered load: TBD.
- Run-to-run variability and possible causes: TBD.

Do not infer that XDP is universally faster from an allowed-traffic benchmark or from small differences within run-to-run variation.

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

The project provides a reproducible framework for comparing traditional Linux firewall rules with a programmable XDP/eBPF implementation. The functional test suite defines a common policy, while the benchmark and analysis scripts enable repeatable measurements. Final performance conclusions will be added after recording the actual results and verifying experimental conditions.

## 12. Future work

- Dynamic BPF-map-based IP and port rules, per-CPU statistics and a management CLI.
- IPv6, VLAN and fragmentation handling with additional regression tests.
- nftables ingress-hook and ruleset scalability experiments.
- Controlled drop-capacity measurement and more precise kernel CPU profiling.
- Native XDP on a supported physical NIC, if available.
- Prometheus/Grafana monitoring and Kubernetes/bpfman integration as separate extensions.

## References

- [Linux kernel BPF documentation](https://docs.kernel.org/bpf/)
- [XDP program type documentation](https://docs.ebpf.io/linux/program-type/BPF_PROG_TYPE_XDP/)
- [XDP tutorial](https://github.com/xdp-project/xdp-tutorial)
- [Netfilter hooks](https://wiki.nftables.org/wiki-nftables/index.php/Netfilter_hooks)
- [iptables manual](https://man7.org/linux/man-pages/man8/iptables.8.html)
- [ip-link manual](https://man7.org/linux/man-pages/man8/ip-link.8.html)
- [iperf3 documentation](https://software.es.net/iperf/invoking.html)
