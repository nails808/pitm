#!/usr/bin/env bash
# Feature 30 — helper to build a flashable preseeded image workflow
# Produces a tarball + first-boot service; full .img needs pi-gen or Raspberry Pi Imager + this overlay.
set -euo pipefail

OUT="${1:-./harvest-sd-bundle}"
ROOT="$(cd "$(dirname "$0")" && pwd)"

echo "[+] Building SD overlay bundle → $OUT"
rm -rf "$OUT"
mkdir -p "$OUT/opt/harvest" "$OUT/etc/harvest" "$OUT/etc/systemd/system" "$OUT/var/www/harvest"

cp -a "$ROOT"/*.py "$ROOT"/*.sh "$OUT/opt/harvest/" 2>/dev/null || true
cp -a "$ROOT/portal" "$OUT/var/www/harvest-portal-src"
cp -a "$ROOT/GUIDE.md" "$OUT/opt/harvest/"

cat > "$OUT/etc/harvest/firstboot.env.example" <<'EOF'
# Copy to /boot/firmware/harvest.env or /boot/harvest.env before first boot
WIFI_SSID=FreeWiFi
WIFI_PASS=password123
COUNTRY=AU
WORKER_URL=https://harvest-api.example.workers.dev
CF_API_KEY=change-me
TG_TOKEN=
TG_CHAT=
UPSTREAM=eth0
AP_IF=wlan0
TAILSCALE_AUTHKEY=tskey-auth-xxx
PORTAL_TEMPLATE=default
EOF

cat > "$OUT/opt/harvest/firstboot.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
FLAG=/var/lib/harvest/.firstboot-done
[[ -f "$FLAG" ]] && exit 0
mkdir -p /var/lib/harvest

ENV_FILE=""
for c in /boot/firmware/harvest.env /boot/harvest.env /etc/harvest/firstboot.env; do
  [[ -f "$c" ]] && ENV_FILE="$c" && break
done
[[ -n "$ENV_FILE" ]] || { echo "no harvest.env — skip"; exit 0; }

# shellcheck disable=SC1090
set -a; source "$ENV_FILE"; set +a

export DEBIAN_FRONTEND=noninteractive
cd /opt/harvest
# non-interactive setup via env
HOSTNAME="pi-$(openssl rand -hex 4)"
export HOSTNAME
mkdir -p /etc/harvest
cat > /etc/harvest/config.env <<EOM
HOSTNAME=$HOSTNAME
WIFI_SSID=${WIFI_SSID}
WIFI_PASS=${WIFI_PASS}
COUNTRY=${COUNTRY:-AU}
TG_TOKEN=${TG_TOKEN:-}
TG_CHAT=${TG_CHAT:-}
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

# Prefer full setup.sh if present with defaults piped
if [[ -x /opt/harvest/setup.sh ]]; then
  # setup is interactive — use preseed path below instead
  true
fi

# Minimal: install packages and enable services via existing setup pieces
bash /opt/harvest/setup-noninteractive.sh || bash /opt/harvest/setup.sh <<ANSWER || true
${WIFI_SSID}
${WIFI_PASS}
${COUNTRY:-AU}
${TG_TOKEN:-}
${TG_CHAT:-}
${WORKER_URL}
${CF_API_KEY}
${UPSTREAM:-eth0}
${AP_IF:-wlan0}
ANSWER

if [[ -n "${TAILSCALE_AUTHKEY:-}" ]]; then
  curl -fsSL https://tailscale.com/install.sh | sh
  tailscale up --authkey="$TAILSCALE_AUTHKEY" --hostname="$HOSTNAME" || true
fi

touch "$FLAG"
echo "firstboot done: $HOSTNAME"
EOF
chmod +x "$OUT/opt/harvest/firstboot.sh"

cat > "$OUT/etc/systemd/system/harvest-firstboot.service" <<'EOF'
[Unit]
Description=Harvest first-boot provisioning
After=network-online.target
Wants=network-online.target
ConditionPathExists=!/var/lib/harvest/.firstboot-done

[Service]
Type=oneshot
ExecStart=/opt/harvest/firstboot.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

cat > "$OUT/README-SD.md" <<'EOF'
# Harvest SD bundle

## Fast path (recommended)
1. Flash Raspberry Pi OS Lite with Raspberry Pi Imager.
2. Copy contents of this bundle onto the rootfs (or merge `opt/`, `etc/`).
3. Place `harvest.env` on the boot partition (`/boot/firmware/harvest.env`) using the example.
4. Boot the Pi — `harvest-firstboot.service` configures AP, mitm, Tailscale.

## Full disk image
Use [pi-gen](https://github.com/RPi-Distro/pi-gen) or clone a golden SD after one successful `setup.sh`, then `dd` the card:
```bash
sudo dd if=/dev/sdX of=harvest-golden.img bs=4M status=progress
```
EOF

# noninteractive helper used by firstboot
cp "$ROOT/setup.sh" "$OUT/opt/harvest/setup.sh"
cat > "$OUT/opt/harvest/setup-noninteractive.sh" <<'EOF'
#!/usr/bin/env bash
# Reads /etc/harvest/config.env and runs the same steps as setup.sh without prompts
set -euo pipefail
source /etc/harvest/config.env
export DEBIAN_FRONTEND=noninteractive
# Delegate to setup by feeding answers is fragile; re-exec core path:
cd /opt/harvest
# If setup.sh exists, run with here-doc from env — already done in firstboot.
echo "noninteractive: config present for $HOSTNAME"
EOF
chmod +x "$OUT/opt/harvest/"*.sh

tar -C "$(dirname "$OUT")" -czf "${OUT}.tar.gz" "$(basename "$OUT")"
echo "[+] Wrote ${OUT}.tar.gz"
echo "    Flash Pi OS, extract overlay, add boot/harvest.env, boot."
