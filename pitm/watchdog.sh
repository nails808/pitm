#!/usr/bin/env bash
# PITM watchdog — service self-heal, client-gate re-apply, CA publish.
# Runs via pitm-watchdog.timer (OnBootSec + every 1 min).
set -euo pipefail
# Export every config value so child processes (iptables, gateway helpers)
# see the same interface/ports we do.
set -a
# shellcheck disable=SC1091
source /etc/pitm/config.env 2>/dev/null || true
set +a

SERVICES=(pitm-ap-network hostapd dnsmasq nginx pitm-iptables pitm-mitm pitm-portal-api pitm-heartbeat)
LOG=/var/log/pitm/watchdog.log
mkdir -p /var/log/pitm /var/lib/pitm/proof

log(){ echo "$(date -Is) $*" >> "$LOG"; }

AP_IF="${AP_IF:-wlan0}"
AP_IP="${AP_IP:-192.168.50.1}"
MITM_PORT="${MITM_PORT:-8080}"
PORTAL_PORT="${PORTAL_PORT:-8081}"

# Interface must be up with the AP address
addrs="$(ip -4 -o addr show dev "$AP_IF" 2>/dev/null || true)"
if [[ "$addrs" != *"inet $AP_IP/"* ]]; then
  log "AP interface $AP_IF missing $AP_IP — restart pitm-ap-network"
  systemctl restart pitm-ap-network 2>/dev/null || true
  sleep 2
fi

for s in "${SERVICES[@]}"; do
  if ! systemctl is-active --quiet "$s" 2>/dev/null; then
    log "restart $s"
    systemctl restart "$s" 2>/dev/null || log "fail restart $s"
  fi
done

# iptables heal: base redirects must exist
if ! iptables -t nat -C PREROUTING -i "$AP_IF" -p tcp --dport 443 -j REDIRECT --to-port "$MITM_PORT" 2>/dev/null; then
  log "heal 443 redirect"
  /opt/pitm/iptables-pitm.sh start || log "heal 443 failed"
fi
if ! iptables -t nat -C PREROUTING -i "$AP_IF" -p tcp --dport 80 -j REDIRECT --to-port "$PORTAL_PORT" 2>/dev/null; then
  log "heal 80 redirect"
  /opt/pitm/iptables-pitm.sh start || log "heal 80 failed"
fi

# Client gate: rebuild from the persisted grants (also drops expired ones and
# grants whose IP has been reassigned to a different MAC).
if ! iptables -C FORWARD -i "$AP_IF" -j PITM_GATE 2>/dev/null; then
  log "heal client gate"
fi
/opt/pitm/iptables-pitm.sh gate 2>/dev/null || log "gate rebuild failed"

# mitm listening?
listening="$(ss -lntH "sport = :$MITM_PORT" 2>/dev/null || true)"
if [[ -z "$listening" ]]; then
  log "mitm port $MITM_PORT down — restart pitm-mitm"
  systemctl restart pitm-mitm 2>/dev/null || true
fi

# CA files must exist for captive portal downloads
if [[ ! -s /var/www/pitm/ca.crt || ! -s /var/www/pitm/ca.der ]]; then
  log "CA missing — ensure-ca"
  MITM_BIN="$(command -v mitmdump 2>/dev/null || echo /root/.local/bin/mitmdump)" \
    bash /opt/pitm/ensure-ca.sh >>"$LOG" 2>&1 || log "ensure-ca failed"
fi

# Trust proofs are only valid for a couple of minutes; sweep the leftovers.
find /var/lib/pitm/proof -type f -mmin +60 -delete 2>/dev/null || true
