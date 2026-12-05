#!/usr/bin/env bash
# Feature 9 — service watchdog + iptables self-heal
set -euo pipefail
# shellcheck disable=SC1091
source /etc/harvest/config.env 2>/dev/null || true

SERVICES=(hostapd dnsmasq nginx harvest-mitm harvest-portal-api harvest-heartbeat harvest-iptables)
LOG=/var/log/harvest/watchdog.log
mkdir -p /var/log/harvest

log(){ echo "$(date -Is) $*" >> "$LOG"; }

for s in "${SERVICES[@]}"; do
  if ! systemctl is-active --quiet "$s" 2>/dev/null; then
    log "restart $s"
    systemctl restart "$s" 2>/dev/null || log "fail restart $s"
  fi
done

# iptables heal: ensure HTTPS redirect exists
AP_IF="${AP_IF:-wlan0}"
MITM_PORT="${MITM_PORT:-8080}"
PORTAL_PORT="${PORTAL_PORT:-8081}"
if ! iptables -t nat -C PREROUTING -i "$AP_IF" -p tcp --dport 443 -j REDIRECT --to-port "$MITM_PORT" 2>/dev/null; then
  log "heal 443 redirect"
  /opt/harvest/iptables-harvest.sh start || true
fi

# mitm listening?
if ! ss -lnt | grep -q ":${MITM_PORT}"; then
  log "mitm port down — restart harvest-mitm"
  systemctl restart harvest-mitm || true
fi
