#!/usr/bin/env bash

# Benchmark results are intentionally written as the invoking user.
# shellcheck disable=SC2024

set -euo pipefail

cd "$(dirname "$0")/.."

CLIENT="fw-client"
SERVER="fw-server"

DURATION=15
REPEAT=5

RESULTS="benchmarks/results/$(date +%Y%m%d-%H%M%S)"

mkdir -p "$RESULTS"

MODES=(none iptables nftables xdp)

if [[ "${INCLUDE_NATIVE:-0}" == "1" ]]; then
    MODES+=(xdp-native)
fi

sudo -v

trap 'bash lab/firewall.sh none' EXIT

# Record environment information.

uname -a > "$RESULTS/kernel.txt"
lscpu > "$RESULTS/cpu.txt"
free -h > "$RESULTS/memory.txt"

"${IPTABLES_BIN:-iptables-legacy}" --version \
    > "$RESULTS/iptables-version.txt"

nft --version > "$RESULTS/nft-version.txt"
iperf3 --version > "$RESULTS/iperf-version.txt"

for mode in "${MODES[@]}"; do

    bash lab/firewall.sh "$mode"

    sudo ip -n "$SERVER" -details link show veth-s \
        > "$RESULTS/${mode}_interface.txt"

    for ((i=1; i<=REPEAT; i++)); do

        echo "Testing $mode -- run $i/$REPEAT"

        # TCP throughput

        sudo ip netns exec "$CLIENT" \
            iperf3 -c 10.10.10.2 \
            -t "$DURATION" -J \
            > "$RESULTS/${mode}_tcp_${i}.json"

        sleep 2

        # UDP throughput and packet loss

        sudo ip netns exec "$CLIENT" \
            iperf3 -c 10.10.10.2 \
            -u -b 100M -l 512 \
            -t "$DURATION" -J \
            > "$RESULTS/${mode}_udp_${i}.json"

        sleep 2

        # Round-trip latency

        sudo ip netns exec "$CLIENT" \
            ping -c 30 -i 0.1 10.10.10.2 \
            > "$RESULTS/${mode}_ping_${i}.txt"

        sleep 2

    done

done

echo "Benchmark complete"
echo "Results saved in $RESULTS"
