
#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

CLIENT="fw-client"

PASSED=0
FAILED=0

test_case() {

    local name="$1"
    local expected="$2"

    shift 2

    local actual=0

    "$@" >/dev/null 2>&1 || actual=$?

    if [[ "$actual" == "$expected" ]]; then

        echo "[PASS] $name"
        PASSED=$((PASSED + 1))

    else

        echo "[FAIL] $name (expected $expected, got $actual)"
        FAILED=$((FAILED + 1))

    fi
}

run_tests() {

    local mode="$1"
    local blocked_status="$2"

    echo
    echo "Testing firewall: $mode"
    echo "------------------------------"

    test_case "TCP 8080 allowed" 0 \
        sudo ip netns exec "$CLIENT" \
        curl -fsS --noproxy '*' --max-time 3 \
        http://10.10.10.2:8080

    test_case "TCP 8081 policy" "$blocked_status" \
        sudo ip netns exec "$CLIENT" \
        curl -fsS --noproxy '*' --max-time 3 \
        http://10.10.10.2:8081

    test_case "UDP 9000 policy" "$blocked_status" \
        sudo ip netns exec "$CLIENT" \
        python3 tests/udp_client.py 9000

    test_case "UDP 9001 allowed" 0 \
        sudo ip netns exec "$CLIENT" \
        python3 tests/udp_client.py 9001

    test_case "ICMP allowed" 0 \
        sudo ip netns exec "$CLIENT" \
        ping -c 2 -W 1 10.10.10.2
}

trap 'bash lab/firewall.sh none' EXIT

# Verify the services before testing firewalls.

bash lab/firewall.sh none

run_tests "baseline" 0

if [[ "$FAILED" != 0 ]]; then
    echo "Baseline failed. Check the test services."
    exit 1
fi

for mode in iptables nftables xdp; do

    bash lab/firewall.sh "$mode"

    run_tests "$mode" 28

done

bash lab/firewall.sh none

run_tests "restored connectivity" 0

echo
echo "=============================="
echo "Passed: $PASSED"
echo "Failed: $FAILED"
echo "=============================="

[[ "$FAILED" == 0 ]]
