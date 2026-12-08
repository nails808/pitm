#!/usr/bin/env bash
# PITM transparent redirects + client gate — idempotent, reboot-safe.
#
# Trust model
#   * 443 → mitmproxy for every client.  mitmproxy presents a certificate
#     signed by the PITM CA, so only a client that installed that CA can load
#     an HTTPS page at all.
#   * 80  → captive portal until the client proves CA trust (portal.py).
#   * Every other forwarded flow from an untrusted client is rejected, so the
#     only things a fresh device can reach are DNS/DHCP, the portal and the
#     TLS endpoint that proves it trusts the CA.
#
# State: /var/lib/pitm/activated_ips.json  { "<ip>": {"mac": "...", "exp": n} }
# Called as: iptables-pitm.sh start|stop|restart|gate
set -euo pipefail
# shellcheck disable=SC1091
source /etc/pitm/config.env 2>/dev/null || true

AP_IF="${AP_IF:-wlan0}"
UPSTREAM="${UPSTREAM:-eth0}"
AP_SUBNET="${AP_SUBNET:-192.168.50}"
MITM_PORT="${MITM_PORT:-8080}"
PORTAL_PORT="${PORTAL_PORT:-8081}"
GATE_TTL="${GATE_TTL:-43200}"
STATE_FILE="/var/lib/pitm/activated_ips.json"

GATE_FWD="PITM_GATE"
GATE_NAT="PITM_NAT"

# Serialise concurrent rebuilds (portal.py, watchdog, systemd can all call us).
if command -v flock >/dev/null 2>&1; then
  exec 9>/run/pitm-gate.lock
  flock -w 20 9
fi

add_if_missing() {
  # $1 = table (empty string for filter), rest = rule args after chain
  local table="$1"; shift
  if [[ -n "$table" ]]; then
    if ! iptables -t "$table" -C "$@" 2>/dev/null; then
      iptables -t "$table" -A "$@"
    fi
  else
    if ! iptables -C "$@" 2>/dev/null; then
      iptables -A "$@"
    fi
  fi
}

gate_entries() {
  # Emit "<ip>\t<mac>\t<exp>" for every grant that has not expired.
  python3 - "$STATE_FILE" "$GATE_TTL" <<'PY' 2>/dev/null || true
import json
import re
import sys
import time

path, ttl = sys.argv[1], int(sys.argv[2])
try:
    with open(path, encoding="utf-8") as fh:
        data = json.load(fh)
    legacy_exp = int(os.path.getmtime(path)) + ttl
except Exception:
    sys.exit(0)

now = int(time.time())
ip_re = re.compile(r"\A\d{1,3}(?:\.\d{1,3}){3}\Z")
if isinstance(data, list):                    # legacy format: ["ip", ...]
    data = {ip: {} for ip in data if isinstance(ip, str)}
if not isinstance(data, dict):
    sys.exit(0)

for ip, meta in data.items():
    if not isinstance(ip, str) or not ip_re.match(ip):
        continue                              # never feed junk to iptables
    if not isinstance(meta, dict):
        meta = {}
    exp = int(meta.get("exp") or 0)
    if exp <= 0:
        exp = legacy_exp                      # legacy grant: stable expiry
    if exp < now:
        continue
    print(f"{ip}\t{meta.get('mac') or ''}\t{exp}")
PY
}

neigh_mac() {
  ip neigh show "$1" dev "$AP_IF" 2>/dev/null \
    | awk '/lladdr/ { for (i = 1; i <= NF; i++) if ($i == "lladdr") { print $(i+1); exit } }' \
    || true
}

gate() {
  local ip mac _exp cur

  iptables -n -L "$GATE_FWD" >/dev/null 2>&1 || iptables -N "$GATE_FWD" 2>/dev/null || true
  iptables -t nat -n -L "$GATE_NAT" >/dev/null 2>&1 || iptables -t nat -N "$GATE_NAT" 2>/dev/null || true
  iptables -F "$GATE_FWD"
  iptables -t nat -F "$GATE_NAT"

  # HTTP/3 cannot be intercepted — keep it off for everyone so browsers fall
  # back to TCP 443, which goes through mitmproxy.
  iptables -A "$GATE_FWD" -p udp --dport 443 -j DROP 2>/dev/null || true

  while IFS=$'\t' read -r ip mac _exp; do
    [[ -n "${ip:-}" ]] || continue
    # If DHCP later hands this address to a different device, revoke the grant.
    cur="$(neigh_mac "$ip")"
    if [[ -n "$mac" && -n "$cur" && "$cur" != "$mac" ]]; then
      continue
    fi
    iptables -A "$GATE_FWD" -s "$ip" -j ACCEPT
    iptables -t nat -A "$GATE_NAT" -s "$ip" -p tcp --dport 80 \
      -j REDIRECT --to-ports "$MITM_PORT"
  done < <(gate_entries)

  # Same-subnet traffic is never gated (clients may talk to each other).
  iptables -A "$GATE_FWD" -d "${AP_SUBNET}.0/24" -j ACCEPT
  # Everything else: no internet until the CA is trusted.
  iptables -A "$GATE_FWD" -j REJECT --reject-with icmp-port-unreachable

  # Exactly one jump from FORWARD / nat PREROUTING, kept at the top so the
  # per-client redirects win over the default portal redirect below.
  while iptables -C FORWARD -i "$AP_IF" -j "$GATE_FWD" 2>/dev/null; do
    iptables -D FORWARD -i "$AP_IF" -j "$GATE_FWD"
  done
  iptables -I FORWARD 1 -i "$AP_IF" -j "$GATE_FWD"

  while iptables -t nat -C PREROUTING -i "$AP_IF" -j "$GATE_NAT" 2>/dev/null; do
    iptables -t nat -D PREROUTING -i "$AP_IF" -j "$GATE_NAT"
  done
  iptables -t nat -I PREROUTING 1 -i "$AP_IF" -j "$GATE_NAT"
}

start() {
  # QUIC/HTTP3 UDP 443 → drop so clients fall back to TCP (interceptable)
  add_if_missing "" INPUT -i "$AP_IF" -p udp --dport 443 -j DROP
  add_if_missing "" FORWARD -i "$AP_IF" -p udp --dport 443 -j DROP

  echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true

  add_if_missing nat POSTROUTING -o "$UPSTREAM" -j MASQUERADE

  # HTTPS → mitm always (this is the CA proof point and the browsing path)
  add_if_missing nat PREROUTING -i "$AP_IF" -p tcp --dport 443 -j REDIRECT --to-port "$MITM_PORT"

  # Default HTTP → captive portal; trusted clients get a higher-priority
  # per-IP REDIRECT to mitm from the PITM_NAT chain.
  add_if_missing nat PREROUTING -i "$AP_IF" -p tcp --dport 80 -j REDIRECT --to-port "$PORTAL_PORT"

  gate

  # Persist for cold boot (netfilter-persistent / iptables-persistent)
  mkdir -p /etc/iptables
  iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
  netfilter-persistent save 2>/dev/null || true
}

stop() {
  while iptables -D FORWARD -i "$AP_IF" -j "$GATE_FWD" 2>/dev/null; do :; done
  while iptables -t nat -D PREROUTING -i "$AP_IF" -j "$GATE_NAT" 2>/dev/null; do :; done
  iptables -F "$GATE_FWD" 2>/dev/null || true
  iptables -X "$GATE_FWD" 2>/dev/null || true
  iptables -t nat -F "$GATE_NAT" 2>/dev/null || true
  iptables -t nat -X "$GATE_NAT" 2>/dev/null || true

  iptables -t nat -D PREROUTING -i "$AP_IF" -p tcp --dport 443 -j REDIRECT --to-port "$MITM_PORT" 2>/dev/null || true
  iptables -t nat -D PREROUTING -i "$AP_IF" -p tcp --dport 80 -j REDIRECT --to-port "$PORTAL_PORT" 2>/dev/null || true
  # legacy per-IP mitm redirects from older installs
  while iptables -t nat -D PREROUTING -i "$AP_IF" -p tcp --dport 80 -j REDIRECT --to-port "$MITM_PORT" 2>/dev/null; do :; done
  iptables -t nat -D POSTROUTING -o "$UPSTREAM" -j MASQUERADE 2>/dev/null || true
  iptables -D INPUT -i "$AP_IF" -p udp --dport 443 -j DROP 2>/dev/null || true
  iptables -D FORWARD -i "$AP_IF" -p udp --dport 443 -j DROP 2>/dev/null || true
}

case "${1:-start}" in
  start) start ;;
  gate) gate ;;
  stop) stop ;;
  restart) stop; start ;;
  *) echo "usage: $0 start|stop|restart|gate"; exit 1 ;;
esac
