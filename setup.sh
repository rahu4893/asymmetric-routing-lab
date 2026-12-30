#!/usr/bin/env bash
# Creates 4 isolated Linux network namespaces:
#   client (192.0.2.10/32) <--> fwa (stateful) <--> server (198.51.100.20/32)
#                          <--> fwb (stateful) <-->
# All addresses are RFC 5737 / RFC 1918 synthetic lab space. No host networking is modified.
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "ERROR: Run as root (sudo ./setup.sh)" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"${SCRIPT_DIR}/cleanup.sh" >/dev/null 2>&1 || true

for ns in scn-client scn-fwa scn-fwb scn-server; do
  ip netns add "${ns}"
  ip -n "${ns}" link set lo up
done

# Point-to-point /30 links (all aligned CIDR blocks)
ip link add veth-cl-a type veth peer name veth-a-cl
ip link add veth-a-srv type veth peer name veth-srv-a
ip link add veth-cl-b type veth peer name veth-b-cl
ip link add veth-b-srv type veth peer name veth-srv-b

ip link set veth-cl-a netns scn-client
ip link set veth-cl-b netns scn-client
ip link set veth-a-cl netns scn-fwa
ip link set veth-a-srv netns scn-fwa
ip link set veth-b-cl netns scn-fwb
ip link set veth-b-srv netns scn-fwb
ip link set veth-srv-a netns scn-server
ip link set veth-srv-b netns scn-server

# Client addressing + loopback client identity (192.0.2.10/32)
ip -n scn-client addr add 192.0.2.10/32 dev lo
ip -n scn-client addr add 10.10.1.2/30 dev veth-cl-a
ip -n scn-client addr add 10.10.2.2/30 dev veth-cl-b
ip -n scn-client link set veth-cl-a up
ip -n scn-client link set veth-cl-b up

# FW-A addressing
ip -n scn-fwa addr add 10.10.1.1/30 dev veth-a-cl
ip -n scn-fwa addr add 10.20.1.1/30 dev veth-a-srv
ip -n scn-fwa link set veth-a-cl up
ip -n scn-fwa link set veth-a-srv up

# FW-B addressing
ip -n scn-fwb addr add 10.10.2.1/30 dev veth-b-cl
ip -n scn-fwb addr add 10.20.2.1/30 dev veth-b-srv
ip -n scn-fwb link set veth-b-cl up
ip -n scn-fwb link set veth-b-srv up

# Server addressing + loopback service VIP (198.51.100.20/32)
ip -n scn-server addr add 198.51.100.20/32 dev lo
ip -n scn-server addr add 10.20.1.2/30 dev veth-srv-a
ip -n scn-server addr add 10.20.2.2/30 dev veth-srv-b
ip -n scn-server link set veth-srv-a up
ip -n scn-server link set veth-srv-b up

# Enable forwarding on firewalls; disable reverse-path filtering so routing asymmetry
# reaches iptables/conntrack cleanly instead of being silently dropped by RPF.
for ns in scn-client scn-fwa scn-fwb scn-server; do
  ip netns exec "${ns}" sysctl -q -w net.ipv4.conf.all.rp_filter=0
  ip netns exec "${ns}" sysctl -q -w net.ipv4.conf.default.rp_filter=0
done

# Apply strict stateful rules on BOTH independent firewalls (no state sync between them)
for ns in scn-fwa scn-fwb; do
  ip netns exec "${ns}" sysctl -q -w net.ipv4.ip_forward=1
  # Ensure strict stateful tracking (mid-stream packets without SYN are INVALID)
  ip netns exec "${ns}" sysctl -q -w net.netfilter.nf_conntrack_tcp_loose=0 2>/dev/null || true
  ip netns exec "${ns}" iptables -P FORWARD DROP
  ip netns exec "${ns}" iptables -F FORWARD
  ip netns exec "${ns}" iptables -A FORWARD -m conntrack --ctstate INVALID -j DROP
  ip netns exec "${ns}" iptables -A FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
  ip netns exec "${ns}" iptables -A FORWARD -m conntrack --ctstate NEW -p tcp --syn -j ACCEPT
done

# Static routes inside FW-A and FW-B toward the two endpoints
ip -n scn-fwa route add 192.0.2.10/32 via 10.10.1.2 dev veth-a-cl
ip -n scn-fwa route add 198.51.100.20/32 via 10.20.1.2 dev veth-a-srv
ip -n scn-fwb route add 192.0.2.10/32 via 10.10.2.2 dev veth-b-cl
ip -n scn-fwb route add 198.51.100.20/32 via 10.20.2.2 dev veth-b-srv

# Client always sends forward SYN via FW-A
ip -n scn-client route add 198.51.100.20/32 via 10.10.1.1 dev veth-cl-a

# Start in symmetric baseline (server returns via FW-A)
ip -n scn-server route add 192.0.2.10/32 via 10.20.1.1 dev veth-srv-a

# Minimal HTTP responder bound to 198.51.100.20:8080 inside scn-server
ip netns exec scn-server python3 -u -c "
import http.server
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header('Content-Type', 'text/plain')
        self.end_headers()
        self.wfile.write(b'ok from 198.51.100.20 via ' + self.client_address[0].encode() + b'\n')
    def log_message(self, *args): pass
http.server.HTTPServer(('198.51.100.20', 8080), H).serve_forever()
" >/tmp/scn-lab-http.log 2>&1 &
echo $! > /tmp/scn-lab-http.pid
sleep 0.5

echo "Lab ready (symmetric baseline: client -> fwa -> server -> fwa -> client)."
