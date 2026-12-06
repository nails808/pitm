#!/usr/bin/env bash
# PITM transparent redirect rules — fully idempotent, reboot-safe with netfilter-persistent
set -euo pipefail
# shellcheck disable=SC1091
source /etc/pitm/config.env 2>/dev/null || true

AP_IF="${AP_IF:-wlan0}"
UPSTREAM="${UPSTREAM:-eth0}"
MITM_PORT="${MITM_PORT:-8080}"
PORTAL_PORT="${PORTAL_PORT:-8081}"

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

start() {
  # QUIC/HTTP3 UDP 443 → drop so clients fall back to TCP (interceptable)
  add_if_missing "" INPUT -i "$AP_IF" -p udp --dport 443 -j DROP
  add_if_missing "" FORWARD -i "$AP_IF" -p udp --dport 443 -j DROP

  echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true

  add_if_missing nat POSTROUTING -o "$UPSTREAM" -j MASQUERADE

  # HTTPS → mitm always
  add_if_missing nat PREROUTING -i "$AP_IF" -p tcp --dport 443 -j REDIRECT --to-port "$MITM_PORT"

  # Default HTTP → captive portal (nginx on PORTAL_PORT)
  # Activated clients get a higher-priority -I REDIRECT to mitm (portal.py)
  add_if_missing nat PREROUTING -i "$AP_IF" -p tcp --dport 80 -j REDIRECT --to-port "$PORTAL_PORT"

  # Persist for cold boot (netfilter-persistent / iptables-persistent)
  mkdir -p /etc/iptables
  iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
  netfilter-persistent save 2>/dev/null || true
}

stop() {
  iptables -t nat -D PREROUTING -i "$AP_IF" -p tcp --dport 443 -j REDIRECT --to-port "$MITM_PORT" 2>/dev/null || true
  iptables -t nat -D PREROUTING -i "$AP_IF" -p tcp --dport 80 -j REDIRECT --to-port "$PORTAL_PORT" 2>/dev/null || true
  # remove per-IP mitm redirects (activated clients)
  while iptables -t nat -D PREROUTING -i "$AP_IF" -p tcp --dport 80 -j REDIRECT --to-port "$MITM_PORT" 2>/dev/null; do :; done
  iptables -t nat -D POSTROUTING -o "$UPSTREAM" -j MASQUERADE 2>/dev/null || true
  iptables -D INPUT -i "$AP_IF" -p udp --dport 443 -j DROP 2>/dev/null || true
  iptables -D FORWARD -i "$AP_IF" -p udp --dport 443 -j DROP 2>/dev/null || true
}

case "${1:-start}" in
  start) start ;;
  stop) stop ;;
  restart) stop; start ;;
  *) echo "usage: $0 start|stop|restart"; exit 1 ;;
esac
