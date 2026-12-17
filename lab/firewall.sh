#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

NS="fw-server"
DEV="veth-s"
IPT="${IPTABLES_BIN:-iptables-legacy}"

MODE="${1:-none}"

case "$MODE" in
    none|iptables|nftables|xdp|xdp-native) ;;
    *)
        echo "Usage: $0 {none|iptables|nftables|xdp|xdp-native}"
        exit 1
        ;;
esac

reset_firewalls() {

    sudo ip netns exec "$NS" "$IPT" -P INPUT ACCEPT
    sudo ip netns exec "$NS" "$IPT" -F INPUT

    if sudo ip netns exec "$NS" nft list table ip firewall_lab \
        >/dev/null 2>&1; then

        sudo ip netns exec "$NS" \
            nft delete table ip firewall_lab
    fi

    sudo ip -n "$NS" link set dev "$DEV" xdpgeneric off 2>/dev/null || true
    sudo ip -n "$NS" link set dev "$DEV" xdpdrv off 2>/dev/null || true
}

echo "[+] Resetting previous firewall"

reset_firewalls

case "$MODE" in

    none)
        echo "[+] No firewall active"
        ;;

    iptables)
        sudo ip netns exec "$NS" "$IPT" \
            -A INPUT -p tcp --dport 8081 -j DROP

        sudo ip netns exec "$NS" "$IPT" \
            -A INPUT -p udp --dport 9000 -j DROP

        echo "[+] iptables firewall active"
        ;;

    nftables)
        sudo ip netns exec "$NS" \
            nft -f nftables/firewall.nft

        echo "[+] nftables firewall active"
        ;;

    xdp)
        sudo ip netns exec "$NS" ip link set \
            dev "$DEV" xdpgeneric \
            obj xdp/firewall.bpf.o sec xdp

        echo "[+] Generic XDP firewall active"
        ;;

    xdp-native)
        sudo ip netns exec "$NS" ip link set \
            dev "$DEV" xdpdrv \
            obj xdp/firewall.bpf.o sec xdp

        echo "[+] Native XDP firewall active"
        ;;

esac
