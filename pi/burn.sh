#!/usr/bin/env bash
# Feature 27 — burn this Pi: wipe logs, disable AP, optional poweroff
set -euo pipefail
CONFIRM="${1:-}"
[[ "$CONFIRM" == "--confirm" ]] || { echo "usage: burn.sh --confirm"; exit 1; }

systemctl stop hostapd pitm-mitm pitm-portal-api pitm-heartbeat 2>/dev/null || true
systemctl disable hostapd pitm-mitm 2>/dev/null || true

# wipe operational data
rm -rf /var/log/pitm /var/lib/pitm /opt/pitm /etc/pitm
rm -f /root/.mitmproxy/* 2>/dev/null || true
journalctl --rotate 2>/dev/null || true
journalctl --vacuum-time=1s 2>/dev/null || true

# clear iptables NAT redirects
iptables -t nat -F 2>/dev/null || true

sync
echo "burn complete — powering off"
poweroff -f 2>/dev/null || shutdown -h now
