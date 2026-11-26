#!/usr/bin/env bash
set -euo pipefail

CLIENT="fw-client"
SERVER="fw-server"

if ip netns list | awk '{print $1}' |
    grep -Fxq -e "$CLIENT" -e "$SERVER"; then
    echo "Lab namespace already exists. Run make clean first."
    exit 1
fi

echo "[+] Creating network namespaces"

sudo ip netns add "$CLIENT"
sudo ip netns add "$SERVER"

echo "[+] Creating virtual interfaces"

sudo ip link add veth-c type veth peer name veth-s

sudo ip link set veth-c netns "$CLIENT"
sudo ip link set veth-s netns "$SERVER"

echo "[+] Configuring IP addresses"

sudo ip -n "$CLIENT" addr add 10.10.10.1/24 dev veth-c
sudo ip -n "$SERVER" addr add 10.10.10.2/24 dev veth-s

sudo ip -n "$CLIENT" link set lo up
sudo ip -n "$SERVER" link set lo up

sudo ip -n "$CLIENT" link set veth-c up
sudo ip -n "$SERVER" link set veth-s up

echo "[+] Testing connectivity"

sudo ip netns exec "$CLIENT" ping -c 3 10.10.10.2

echo "[SUCCESS] Laboratory is ready"
