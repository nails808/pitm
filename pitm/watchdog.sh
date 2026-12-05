#!/usr/bin/env bash
# Feature 9 — service watchdog + iptables self-heal + CA publish
set -euo pipefail
# shellcheck disable=SC1091
source /etc/pitm/config.env 2>/dev/null || true

SERVICES=(hostapd dnsmasq nginx pitm-mitm pitm-portal-api pitm-heartbeat pitm-iptables)
LOG=/var/log/pitm/watchdog.log
mkdir -p /var/log/pitm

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
  /opt/pitm/iptables-pitm.sh start || true
fi

# mitm listening?
if ! ss -lnt | grep -q ":${MITM_PORT}"; then
  log "mitm port down — restart pitm-mitm"
  systemctl restart pitm-mitm || true
fi

# CA files must exist for captive portal downloads
if [[ ! -s /var/www/pitm/ca.crt || ! -s /var/www/pitm/ca.der ]]; then
  log "CA missing — ensure-ca"
  MITM_BIN="$(command -v mitmdump 2>/dev/null || echo /root/.local/bin/mitmdump)" \
    bash /opt/pitm/ensure-ca.sh >>"$LOG" 2>&1 || log "ensure-ca failed"
fi
