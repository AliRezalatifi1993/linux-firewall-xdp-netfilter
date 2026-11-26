#!/usr/bin/env bash
set -euo pipefail

for ns in fw-client fw-server; do

    if ip netns list | awk '{print $1}' |
        grep -Fxq "$ns"; then

        echo "[+] Cleaning namespace: $ns"

        sudo ip netns pids "$ns" |
            xargs -r sudo kill -TERM

        sudo ip netns del "$ns"
    fi

done

echo "[SUCCESS] Laboratory removed"
