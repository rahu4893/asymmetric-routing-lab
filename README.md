# Asymmetric Routing Lab (Linux `ip netns` + `iptables`)

Reproducible, synthetic lab proving why two independent stateful firewalls drop asymmetric TCP return traffic (`SYN-ACK`) — and how restoring route symmetry fixes it immediately.

Companion lab for **[Asymmetric Routing Through Stateful Firewalls](https://securitycloudnetwork.com/guides/firewalls/asymmetric-routing-stateful-firewalls/)**.

## Topology (100% Synthetic RFC 5737 / RFC 1918 Space)

```text
               ┌─── 10.10.1.0/30 ─── [ scn-fwa ] ─── 10.20.1.0/30 ───┐
[ scn-client ] │                     (stateful)                      │ [ scn-server ]
 192.0.2.10/32 │                  no shared state                    │ 198.51.100.20/32:8080
               └─── 10.10.2.0/30 ─── [ scn-fwb ] ─── 10.20.2.0/30 ───┘
                                     (stateful)
```

- **Forward path (always):** `scn-client` → `scn-fwa` → `scn-server` (`SYN` creates session state on `scn-fwa`).
- **`break.sh` (asymmetric):** `scn-server` returns `SYN-ACK` via `scn-fwb`, which has no session entry and drops it under `iptables -m conntrack --ctstate INVALID -j DROP` (`nf_conntrack_tcp_loose=0`).
- **`fix.sh` (symmetric):** `scn-server` returns `SYN-ACK` via `scn-fwa`, restoring HTTP `200 OK` with `0` invalid drops on `scn-fwb`.

## Prerequisites

- Linux kernel with `iproute2`, `iptables` (`xt_conntrack` / `nf_conntrack`), `curl`, and `python3`
- Root privileges (`sudo`) for isolated network namespaces (does **not** modify host interfaces or default routes)

## Quick Start

```bash
chmod +x setup.sh break.sh fix.sh verify.sh cleanup.sh

sudo ./setup.sh
sudo ./verify.sh expect-pass   # Baseline: symmetric -> HTTP 200 OK
sudo ./break.sh
sudo ./verify.sh expect-fail   # Asymmetric -> timeout + FW-B INVALID drops >= 1
sudo ./fix.sh
sudo ./verify.sh expect-pass   # Restored -> HTTP 200 OK, 0 FW-B INVALID drops
sudo ./cleanup.sh
```

## Files

| File | Purpose |
|---|---|
| `setup.sh` | Builds the 4 namespaces, `/30` `veth` links, strict `iptables` stateful rules, and Python HTTP responder on `198.51.100.20:8080` |
| `break.sh` | Points server return route for `192.0.2.10/32` through `scn-fwb` and zeros firewall counters |
| `fix.sh` | Restores server return route for `192.0.2.10/32` through `scn-fwa` and zeros firewall counters |
| `verify.sh` | Runs `curl -m 3`, prints `iptables -nvL FORWARD`, and asserts expected pass/fail behavior |
| `cleanup.sh` | Kills the lab HTTP responder and deletes all 4 namespaces |
| `.github/workflows/lab-test.yml` | Runs the full break → verify → fix → verify cycle on Ubuntu in GitHub Actions |

## License

MIT — see [LICENSE](LICENSE). All code and IP ranges are synthetic; zero employer or customer configuration is included.
