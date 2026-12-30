#!/usr/bin/env bash
# Injects asymmetric return routing: server sends SYN-ACK through FW-B instead of FW-A.
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "ERROR: Run as root (sudo ./break.sh)" >&2
  exit 1
fi

ip netns exec scn-fwa iptables -Z FORWARD
ip netns exec scn-fwb iptables -Z FORWARD
ip -n scn-server route replace 192.0.2.10/32 via 10.20.2.1 dev veth-srv-b

echo "BROKEN: forward SYN uses FW-A (10.10.1.1); return SYN-ACK uses FW-B (10.20.2.1)."
