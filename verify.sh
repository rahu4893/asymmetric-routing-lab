#!/usr/bin/env bash
# Proves whether the current path succeeds or drops out-of-state SYN-ACK on FW-B.
# Usage: sudo ./verify.sh [expect-fail|expect-pass]
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "ERROR: Run as root (sudo ./verify.sh)" >&2
  exit 1
fi

MODE="${1:-auto}"
echo "=== Environment ==="
echo "kernel: $(uname -r)"
echo "date:   $(date -u +%Y-%m-%d)"
echo "server route to 192.0.2.10/32: $(ip -n scn-server route get 192.0.2.10 | tr '\n' ' ')"

echo "=== HTTP probe (timeout 3s) ==="
HTTP_RC=0
HTTP_OUT="$(ip netns exec scn-client curl -sS -m 3 --interface 192.0.2.10 -w '\nHTTP_STATUS=%{http_code}\n' http://198.51.100.20:8080/ 2>&1)" || HTTP_RC=$?
echo "${HTTP_OUT}"
echo "curl_exit=${HTTP_RC}"

echo "=== FW-A FORWARD counters ==="
ip netns exec scn-fwa iptables -nvL FORWARD
echo "=== FW-B FORWARD counters ==="
ip netns exec scn-fwb iptables -nvL FORWARD

FWB_INVALID_PKTS="$(ip netns exec scn-fwb iptables -nvxL FORWARD | awk '/ctstate INVALID/ {print $1; exit}')"
echo "fwb_invalid_drop_pkts=${FWB_INVALID_PKTS:-0}"

if [[ "${MODE}" == "expect-fail" ]]; then
  if [[ "${HTTP_RC}" -eq 0 ]]; then
    echo "ASSERT FAILED: expected timeout/failure under asymmetric routing, got HTTP 200." >&2
    exit 1
  fi
  if [[ "${FWB_INVALID_PKTS:-0}" -lt 1 ]]; then
    echo "ASSERT FAILED: expected FW-B ctstate INVALID drop counter >= 1, got ${FWB_INVALID_PKTS:-0}." >&2
    exit 1
  fi
  echo "ASSERT PASSED: asymmetric return caused timeout and FW-B dropped ${FWB_INVALID_PKTS} INVALID packet(s)."
elif [[ "${MODE}" == "expect-pass" ]]; then
  if [[ "${HTTP_RC}" -ne 0 ]] || ! echo "${HTTP_OUT}" | grep -q 'HTTP_STATUS=200'; then
    echo "ASSERT FAILED: expected HTTP 200 under symmetric routing." >&2
    exit 1
  fi
  if [[ "${FWB_INVALID_PKTS:-0}" -ne 0 ]]; then
    echo "ASSERT FAILED: expected 0 INVALID drops on FW-B, got ${FWB_INVALID_PKTS}." >&2
    exit 1
  fi
  echo "ASSERT PASSED: symmetric routing returned HTTP 200 with 0 INVALID drops on FW-B."
fi
