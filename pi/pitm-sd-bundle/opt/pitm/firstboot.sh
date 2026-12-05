#!/usr/bin/env bash
set -euo pipefail
FLAG=/var/lib/pitm/.firstboot-done
[[ -f "$FLAG" ]] && exit 0
mkdir -p /var/lib/pitm /etc/pitm /opt/pitm /var/log/pitm

# user + SSH
/usr/local/sbin/pitm-create-user.sh || true
# Raspberry Pi OS: enable SSH
systemctl enable ssh 2>/dev/null || systemctl enable sshd 2>/dev/null || true
systemctl start ssh 2>/dev/null || systemctl start sshd 2>/dev/null || true
# touch legacy enable flag for some images
touch /boot/ssh /boot/firmware/ssh 2>/dev/null || true

ENV_FILE=""
for c in /boot/firmware/pitm.env /boot/pitm.env /etc/pitm/firstboot.env; do
  [[ -f "$c" ]] && ENV_FILE="$c" && break
done
[[ -n "$ENV_FILE" ]] || { echo "no pitm.env — user/ssh only"; touch "$FLAG"; exit 0; }

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

HOSTNAME="pi-$(openssl rand -hex 4)"
hostnamectl set-hostname "$HOSTNAME" 2>/dev/null || echo "$HOSTNAME" > /etc/hostname
cat > /etc/pitm/config.env <<EOM
HOSTNAME=$HOSTNAME
WIFI_SSID=${WIFI_SSID}
WIFI_PASS=${WIFI_PASS}
COUNTRY=${COUNTRY:-AU}
WORKER_URL=${WORKER_URL}
CF_API_KEY=${CF_API_KEY}
UPSTREAM=${UPSTREAM:-eth0}
AP_IF=${AP_IF:-wlan0}
AP_SUBNET=192.168.50
AP_IP=192.168.50.1
MITM_PORT=8080
PORTAL_PORT=8081
PORTAL_TEMPLATE=${PORTAL_TEMPLATE:-default}
EOM
chmod 600 /etc/pitm/config.env

export DEBIAN_FRONTEND=noninteractive
if [[ -x /opt/pitm/setup.sh ]]; then
  bash /opt/pitm/setup.sh <<ANSWER || true
${WIFI_SSID}
${WIFI_PASS}
${COUNTRY:-AU}
${WORKER_URL}
${CF_API_KEY}
${UPSTREAM:-eth0}
${AP_IF:-wlan0}
ANSWER
fi

if [[ -n "${TAILSCALE_AUTHKEY:-}" ]]; then
  curl -fsSL https://tailscale.com/install.sh | sh
  tailscale up --authkey="$TAILSCALE_AUTHKEY" --hostname="$HOSTNAME" || true
fi

touch "$FLAG"
echo "firstboot done: $HOSTNAME user=pitm"
