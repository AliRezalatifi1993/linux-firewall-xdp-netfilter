#!/usr/bin/env bash

# Benchmark results are intentionally written as the invoking user.
# shellcheck disable=SC2024

set -euo pipefail

cd "$(dirname "$0")/.."

CLIENT="fw-client"
SERVER="fw-server"
SERVER_IP="10.10.10.2"

DURATION="${DURATION:-15}"
REPEAT="${REPEAT:-5}"

RESULTS="benchmarks/results/$(date +%Y%m%d-%H%M%S)"

mkdir -p "$RESULTS"

# Modes can be overridden, e.g.:  MODES="xdp" make benchmark
read -r -a MODES <<< "${MODES:-none iptables nftables xdp}"

if [[ "${INCLUDE_NATIVE:-0}" == "1" ]]; then
    MODES+=(xdp-native)
fi

sudo -v

cleanup() {
    bash lab/firewall.sh none || true
    sudo ip netns exec "$SERVER" pkill -x iperf3 2>/dev/null || true
}

trap cleanup EXIT

# Start a fresh iperf3 server in the server namespace (daemon mode).

sudo ip netns exec "$SERVER" pkill -x iperf3 2>/dev/null || true
sudo ip netns exec "$SERVER" iperf3 -s -D
sleep 1

# Record environment information.

uname -a > "$RESULTS/kernel.txt"
lscpu > "$RESULTS/cpu.txt"
free -h > "$RESULTS/memory.txt"

"${IPTABLES_BIN:-iptables-legacy}" --version \
    > "$RESULTS/iptables-version.txt"

nft --version > "$RESULTS/nft-version.txt"
iperf3 --version > "$RESULTS/iperf-version.txt"

check_run() {
    # Stop if iperf3 reported an error or produced no throughput.
    local file="$1"

    if grep -q '"error"' "$file" || ! grep -q '"bits_per_second"' "$file"; then
        echo "[!] Run failed: $file"
        cat "$file"
        exit 1
    fi
}

for mode in "${MODES[@]}"; do

    bash lab/firewall.sh "$mode"

    sudo ip -n "$SERVER" -details link show veth-s \
        > "$RESULTS/${mode}_interface.txt"

    # Warm-up run (not saved) so the first measured run is not an outlier.

    echo "Warm-up for $mode"
    sudo ip netns exec "$CLIENT" \
        iperf3 -c "$SERVER_IP" -t 3 > /dev/null

    sleep 2

    for ((i=1; i<=REPEAT; i++)); do

        echo "Testing $mode -- run $i/$REPEAT"

        # TCP throughput

        sudo ip netns exec "$CLIENT" \
            iperf3 -c "$SERVER_IP" \
            -t "$DURATION" -J \
            > "$RESULTS/${mode}_tcp_${i}.json"

        check_run "$RESULTS/${mode}_tcp_${i}.json"

        sleep 2

        # UDP throughput and packet loss

        sudo ip netns exec "$CLIENT" \
            iperf3 -c "$SERVER_IP" \
            -u -b 100M -l 512 \
            -t "$DURATION" -J \
            > "$RESULTS/${mode}_udp_${i}.json"

        check_run "$RESULTS/${mode}_udp_${i}.json"

        sleep 2

        # Round-trip latency

        sudo ip netns exec "$CLIENT" \
            ping -c 30 -i 0.1 "$SERVER_IP" \
            > "$RESULTS/${mode}_ping_${i}.txt"

        sleep 2

    done

done

echo "Benchmark complete"
echo "Results saved in $RESULTS"
