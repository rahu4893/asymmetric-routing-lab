#!/usr/bin/env bash
# Restores symmetric return routing: server returns traffic via FW-A (same firewall as SYN).
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "ERROR: Run as root (sudo ./fix.sh)" >&2
  exit 1
fi

ip netns exec scn-fwa iptables -Z FORWARD
ip netns exec scn-fwb iptables -Z FORWARD
ip -n scn-server route replace 192.0.2.10/32 via 10.20.1.1 dev veth-srv-a

echo "FIXED: forward SYN and return SYN-ACK both traverse FW-A."
