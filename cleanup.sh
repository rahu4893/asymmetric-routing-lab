#!/usr/bin/env bash
# Removes all lab network namespaces and the temporary HTTP server.
set -euo pipefail

if [[ -f /tmp/scn-lab-http.pid ]]; then
  kill "$(cat /tmp/scn-lab-http.pid)" 2>/dev/null || true
  rm -f /tmp/scn-lab-http.pid
fi
rm -f /tmp/scn-lab-http.log

for ns in scn-client scn-fwa scn-fwb scn-server; do
  ip netns del "${ns}" 2>/dev/null || true
done

echo "Cleanup complete."
