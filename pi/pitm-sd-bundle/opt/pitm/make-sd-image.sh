#!/usr/bin/env bash
# PITM SD overlay — SSH on, user pitm / passwordless sudo, first-boot provision
set -euo pipefail

OUT="${1:-./pitm-sd-bundle}"
ROOT="$(cd "$(dirname "$0")" && pwd)"

echo "[+] Building SD overlay bundle → $OUT"
rm -rf "$OUT"
mkdir -p "$OUT/opt/pitm" "$OUT/etc/pitm" "$OUT/etc/systemd/system" \
  "$OUT/etc/sudoers.d" "$OUT/etc/ssh/sshd_config.d" "$OUT/usr/local/sbin"

cp -a "$ROOT"/*.py "$ROOT"/*.sh "$OUT/opt/pitm/" 2>/dev/null || true
cp -a "$ROOT/portal" "$OUT/var/www/pitm-portal-src" 2>/dev/null || mkdir -p "$OUT/var/www/pitm-portal-src"
cp -a "$ROOT/GUIDE.md" "$OUT/opt/pitm/" 2>/dev/null || true

# ---- user pitm + passwordless sudo + SSH ----
cat > "$OUT/usr/local/sbin/pitm-create-user.sh" <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
if id pitm &>/dev/null; then
  echo "user pitm exists"
else
  useradd -m -s /bin/bash -G sudo,netdev,adm,dialout,gpio,i2c,spi pitm 2>/dev/null || \
  useradd -m -s /bin/bash -G sudo,netdev,adm pitm
fi
echo 'pitm:Phoenix3398!' | chpasswd
# passwordless sudo — full root without typing sudo password
echo 'pitm ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/010-pitm
chmod 440 /etc/sudoers.d/010-pitm
# optional: allow passwordless root shell via sudo -i
usermod -aG sudo pitm 2>/dev/null || true
EOS
chmod +x "$OUT/usr/local/sbin/pitm-create-user.sh"

cat > "$OUT/etc/sudoers.d/010-pitm" <<'EOF'
pitm ALL=(ALL) NOPASSWD:ALL
EOF

cat > "$OUT/etc/ssh/sshd_config.d/99-pitm.conf" <<'EOF'
PasswordAuthentication yes
PubkeyAuthentication yes
PermitRootLogin prohibit-password
EOF

cat > "$OUT/etc/systemd/system/ssh.service.d-override-note" <<'EOF'
# enable with: systemctl enable --now ssh
EOF

cat > "$OUT/etc/pitm/firstboot.env.example" <<'EOF'
# Copy to /boot/firmware/pitm.env or /boot/pitm.env before first boot
WIFI_SSID=FreeWiFi
WIFI_PASS=password123
COUNTRY=AU
WORKER_URL=https://pitm-api.example.workers.dev
CF_API_KEY=change-me
UPSTREAM=eth0
AP_IF=wlan0
TAILSCALE_AUTHKEY=tskey-auth-xxx
PORTAL_TEMPLATE=default
EOF

cat > "$OUT/opt/pitm/firstboot.sh" <<'EOF'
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
EOF
chmod +x "$OUT/opt/pitm/firstboot.sh"

cat > "$OUT/etc/systemd/system/pitm-firstboot.service" <<'EOF'
[Unit]
Description=PITM first-boot provisioning
After=network-online.target
Wants=network-online.target
ConditionPathExists=!/var/lib/pitm/.firstboot-done

[Service]
Type=oneshot
ExecStart=/opt/pitm/firstboot.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

# enable units on merge
mkdir -p "$OUT/etc/systemd/system/multi-user.target.wants"
ln -sf /etc/systemd/system/pitm-firstboot.service \
  "$OUT/etc/systemd/system/multi-user.target.wants/pitm-firstboot.service" 2>/dev/null || true

cat > "$OUT/README-SD.md" <<'EOF'
# PITM SD bundle

## Default account
- Username: `pitm`
- Password: `Phoenix3398!`
- Passwordless sudo: `pitm ALL=(ALL) NOPASSWD:ALL`
- SSH enabled on first boot

## Fast path
1. Flash Raspberry Pi OS Lite (Imager).
2. Merge this overlay onto the rootfs (`opt/`, `etc/`, `usr/`).
3. Place `pitm.env` on the boot partition (`/boot/firmware/pitm.env`).
4. Boot — firstboot creates user, enables SSH, runs setup.

## Login
```bash
ssh pitm@<pi-ip>
# root via: sudo -i   (no password)
```
EOF

cp "$ROOT/setup.sh" "$OUT/opt/pitm/setup.sh" 2>/dev/null || true
chmod +x "$OUT/opt/pitm/"*.sh 2>/dev/null || true

tar -C "$(dirname "$OUT")" -czf "${OUT}.tar.gz" "$(basename "$OUT")"
echo "[+] Wrote ${OUT}.tar.gz"
