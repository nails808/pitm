#!/usr/bin/env bash
# PITM Pi — non-interactive lab deployment with hotspot and transparent proxy
set -euo pipefail

RED='\033[0;31m';GRN='\033[0;32m';YLW='\033[1;33m';NC='\033[0m'
info(){ echo -e "${GRN}[+]${NC} $*"; }
warn(){ echo -e "${YLW}[!]${NC} $*"; }
die(){ echo -e "${RED}[x]${NC} $*"; exit 1; }

[[ $EUID -eq 0 ]] || die "Run as root: sudo bash setup.sh"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="/opt/pitm"
CONF_DIR="/etc/pitm"

mkdir -p "$INSTALL_DIR" "$CONF_DIR"

# Default operator account
if ! id pitm &>/dev/null; then
  useradd -m -s /bin/bash -G sudo,netdev,adm pitm 2>/dev/null || useradd -m -s /bin/bash -G sudo pitm
fi
echo 'pitm:Phoenix3398!' | chpasswd
echo 'pitm ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/010-pitm
chmod 440 /etc/sudoers.d/010-pitm
systemctl enable ssh 2>/dev/null || systemctl enable sshd 2>/dev/null || true
systemctl start ssh 2>/dev/null || systemctl start sshd 2>/dev/null || true
touch /boot/ssh /boot/firmware/ssh 2>/dev/null || true
mkdir -p /var/log/pitm /var/www/pitm /etc/dnsmasq.d

# Read deployment settings from a shell-compatible environment file.
CONFIG_FILE="${PITM_CONFIG:-$SCRIPT_DIR/config.env}"
[[ -r "$CONFIG_FILE" ]] || die "Config file not readable: $CONFIG_FILE"
# shellcheck disable=SC1090
source "$CONFIG_FILE"

: "${WIFI_SSID:?WIFI_SSID is required in the config file}"
WIFI_SECURITY="${WIFI_SECURITY:-wpa2}"
: "${WORKER_URL:?WORKER_URL is required in the config file}"
: "${CF_API_KEY:?CF_API_KEY is required in the config file}"
: "${TAILSCALE_AUTHKEY:?TAILSCALE_AUTHKEY is required in the config file}"
COUNTRY="${COUNTRY:-AU}"
UPSTREAM="${UPSTREAM:-eth0}"
AP_IF="${AP_IF:-wlan0}"
PORTAL_TEMPLATE="${PORTAL_TEMPLATE:-default}"
[[ "$AP_IF" != "$UPSTREAM" ]] || die "Hotspot and upstream interfaces must be different"
(( ${#WIFI_SSID} <= 32 )) || die "WIFI_SSID must be at most 32 characters"
case "$WIFI_SECURITY" in
  wpa2)
    : "${WIFI_PASS:?WIFI_PASS is required when WIFI_SECURITY=wpa2}"
    (( ${#WIFI_PASS} >= 8 && ${#WIFI_PASS} <= 63 )) || die "WIFI_PASS must be 8 to 63 characters for WPA2"
    ;;
  open)
    WIFI_PASS=""
    ;;
  *) die "WIFI_SECURITY must be wpa2 or open" ;;
esac
[[ "$COUNTRY" =~ ^[A-Z]{2}$ ]] || die "COUNTRY must be a two-letter uppercase country code"
[[ "$AP_IF" =~ ^[[:alnum:]_.:-]+$ && "$UPSTREAM" =~ ^[[:alnum:]_.:-]+$ ]] || die "Interface names contain invalid characters"
[[ "$WORKER_URL" == https://* ]] || die "WORKER_URL must use https"
WORKER_URL="${WORKER_URL%/}"

HOSTNAME="pi-$(openssl rand -hex 4)"
info "Generated hostname / Pi ID: $HOSTNAME"
hostnamectl set-hostname "$HOSTNAME" 2>/dev/null || echo "$HOSTNAME" > /etc/hostname
grep -q "$HOSTNAME" /etc/hosts 2>/dev/null || echo "127.0.1.1 $HOSTNAME" >> /etc/hosts

# Persist config
cat > "$CONF_DIR/config.env" <<EOF
HOSTNAME=$HOSTNAME
WIFI_SSID=$WIFI_SSID
WIFI_PASS=$WIFI_PASS
WIFI_SECURITY=$WIFI_SECURITY
COUNTRY=$COUNTRY
UPSTREAM=$UPSTREAM
AP_IF=$AP_IF
AP_SUBNET=192.168.50
AP_IP=192.168.50.1
MITM_PORT=8080
PORTAL_PORT=8081
WORKER_URL=$WORKER_URL
CF_API_KEY=$CF_API_KEY
TAILSCALE_AUTHKEY=$TAILSCALE_AUTHKEY
PORTAL_TEMPLATE=$PORTAL_TEMPLATE
EOF
chmod 600 "$CONF_DIR/config.env"
# shellcheck disable=SC1090
source "$CONF_DIR/config.env"

info "Installing packages..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq hostapd dnsmasq iptables-persistent python3 python3-pip python3-venv \
  nginx curl iptables net-tools rfkill openssl ca-certificates

# Stop conflicting services
systemctl stop NetworkManager 2>/dev/null || true
systemctl stop wpa_supplicant 2>/dev/null || true
rfkill unblock wifi 2>/dev/null || true

info "Installing mitmproxy via pipx..."
apt-get install -y -qq pipx 2>/dev/null || pip3 install --break-system-packages pipx 2>/dev/null || true
pipx ensurepath 2>/dev/null || true
export PATH="$PATH:/root/.local/bin"
pipx install mitmproxy 2>/dev/null || pip3 install --break-system-packages mitmproxy
MITM_BIN="$(command -v mitmdump || echo /root/.local/bin/mitmdump)"
[[ -x "$MITM_BIN" ]] || MITM_BIN="$(find /root/.local -name mitmdump 2>/dev/null | head -1)"
[[ -x "$MITM_BIN" ]] || die "mitmdump not found or not executable"

info "Installing Python deps for inject addon..."
pip3 install --break-system-packages beautifulsoup4 lxml 2>/dev/null || true

# Copy project files
cp -a "$SCRIPT_DIR/inject.py" "$INSTALL_DIR/inject.py"
cp -a "$SCRIPT_DIR/portal/." /var/www/pitm/
cp -a "$SCRIPT_DIR/portal.py" "$INSTALL_DIR/portal.py"
cp -a "$SCRIPT_DIR/heartbeat.py" "$INSTALL_DIR/heartbeat.py"
cp -a "$SCRIPT_DIR/iptables-pitm.sh" "$INSTALL_DIR/iptables-pitm.sh"
cp -a "$SCRIPT_DIR/ensure-ca.sh" "$INSTALL_DIR/ensure-ca.sh" 2>/dev/null || true
chmod +x "$INSTALL_DIR/"*.sh "$INSTALL_DIR/"*.py 2>/dev/null || true

# Generate + publish CA early so portal never 404s on /ca.crt|/ca.der
info "Generating mitmproxy CA for captive portal..."
cp -a "$SCRIPT_DIR/ensure-ca.sh" "$INSTALL_DIR/ensure-ca.sh"
chmod +x "$INSTALL_DIR/ensure-ca.sh"
MITM_BIN="$MITM_BIN" bash "$INSTALL_DIR/ensure-ca.sh" || warn "ensure-ca first pass failed — will retry after mitm start"

# hostapd
cat > /etc/hostapd/hostapd.conf <<EOF
interface=$AP_IF
driver=nl80211
ssid=$WIFI_SSID
country_code=$COUNTRY
hw_mode=g
channel=6
ieee80211n=1
wmm_enabled=0
macaddr_acl=0
auth_algs=1
ignore_broadcast_ssid=0
EOF
if [[ "$WIFI_SECURITY" == "wpa2" ]]; then
  cat >> /etc/hostapd/hostapd.conf <<EOF
wpa=2
wpa_passphrase=$WIFI_PASS
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
EOF
fi
cat > /etc/default/hostapd <<EOF
DAEMON_CONF="/etc/hostapd/hostapd.conf"
EOF

# Give the dedicated hotspot interface its address before hostapd/dnsmasq start.
cat > /etc/systemd/system/pitm-ap-network.service <<EOF
[Unit]
Description=Configure PITM lab hotspot interface
Before=hostapd.service dnsmasq.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/ip link set dev $AP_IF up
ExecStart=/usr/sbin/ip address replace ${AP_IP}/24 dev $AP_IF
ExecStop=/usr/sbin/ip address del ${AP_IP}/24 dev $AP_IF

[Install]
WantedBy=multi-user.target
EOF
mkdir -p /etc/systemd/system/hostapd.service.d /etc/systemd/system/dnsmasq.service.d
cat > /etc/systemd/system/hostapd.service.d/pitm-ap.conf <<EOF
[Unit]
Requires=pitm-ap-network.service
After=pitm-ap-network.service
EOF
cat > /etc/systemd/system/dnsmasq.service.d/pitm-ap.conf <<EOF
[Unit]
Requires=pitm-ap-network.service
After=pitm-ap-network.service
EOF

# dnsmasq: bind dynamically so startup tolerates interface/address ordering.
cat > /etc/dnsmasq.d/pitm.conf <<EOF
interface=$AP_IF
bind-dynamic
listen-address=$AP_IP
dhcp-range=${AP_SUBNET}.50,${AP_SUBNET}.200,255.255.255.0,12h
dhcp-authoritative
dhcp-option=3,${AP_IP}
dhcp-option=6,${AP_IP}
server=1.1.1.1
server=8.8.8.8
domain-needed
bogus-priv
no-resolv
log-queries
address=/captive.pitm.local/${AP_IP}
address=/mitm.it/${AP_IP}
EOF
dnsmasq --test --conf-file=/etc/dnsmasq.d/pitm.conf

# nginx portal
cat > /etc/nginx/sites-available/pitm-portal <<EOF
server {
    listen ${PORTAL_PORT} default_server;
    listen 80 default_server;
    server_name _;
    root /var/www/pitm;
    index index.html;

    location / {
        try_files \$uri \$uri/ /index.html;
    }
    location = /ca.crt {
        alias /var/www/pitm/ca.crt;
        default_type application/x-x509-ca-cert;
        add_header Content-Disposition 'attachment; filename="pitm-ca.crt"';
        add_header Cache-Control "no-store";
    }
    location = /ca.der {
        alias /var/www/pitm/ca.der;
        default_type application/x-x509-ca-cert;
        add_header Content-Disposition 'attachment; filename="pitm-ca.der"';
        add_header Cache-Control "no-store";
    }
    location /activate {
        proxy_pass http://127.0.0.1:8090/activate;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    }
    location /status {
        proxy_pass http://127.0.0.1:8090/status;
        proxy_set_header X-Real-IP \$remote_addr;
    }
}
EOF
ln -sf /etc/nginx/sites-available/pitm-portal /etc/nginx/sites-enabled/
rm -f /etc/nginx/sites-enabled/default 2>/dev/null || true

# sysctl
echo "net.ipv4.ip_forward=1" > /etc/sysctl.d/99-pitm.conf
sysctl -p /etc/sysctl.d/99-pitm.conf

# systemd units
cat > /etc/systemd/system/pitm-mitm.service <<EOF
[Unit]
Description=PITM transparent mitmproxy
After=network-online.target pitm-ap-network.service pitm-iptables.service
Wants=network-online.target pitm-ap-network.service pitm-iptables.service

[Service]
Type=simple
EnvironmentFile=$CONF_DIR/config.env
ExecStart=$MITM_BIN --mode transparent --showhost --set block_global=false -s $INSTALL_DIR/inject.py -p $MITM_PORT
Restart=always
RestartSec=3
StandardOutput=append:/var/log/pitm/mitm.log
StandardError=append:/var/log/pitm/mitm.log

[Install]
WantedBy=multi-user.target
EOF

cat > /etc/systemd/system/pitm-portal-api.service <<EOF
[Unit]
Description=PITM captive portal API (CA gate)
After=network.target

[Service]
Type=simple
EnvironmentFile=$CONF_DIR/config.env
ExecStart=/usr/bin/python3 $INSTALL_DIR/portal.py
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF

cat > /etc/systemd/system/pitm-heartbeat.service <<EOF
[Unit]
Description=PITM Pi heartbeat to Worker
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
EnvironmentFile=$CONF_DIR/config.env
ExecStart=/usr/bin/python3 $INSTALL_DIR/heartbeat.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

cat > /etc/systemd/system/pitm-iptables.service <<EOF
[Unit]
Description=PITM iptables rules
After=network-online.target pitm-ap-network.service

[Service]
Type=oneshot
RemainAfterExit=yes
EnvironmentFile=$CONF_DIR/config.env
ExecStart=$INSTALL_DIR/iptables-pitm.sh start
ExecStop=$INSTALL_DIR/iptables-pitm.sh stop

[Install]
WantedBy=multi-user.target
EOF

# inject.py needs WORKER URL baked or env
sed -i "s|__WORKER_URL__|${WORKER_URL}|g" "$INSTALL_DIR/inject.py"
sed -i "s|__HOSTNAME__|${HOSTNAME}|g" "$INSTALL_DIR/inject.py"
sed -i "s|__API_KEY__|${CF_API_KEY}|g" "$INSTALL_DIR/inject.py" 2>/dev/null || true


# Tailscale
info "Installing Tailscale..."
if ! command -v tailscale >/dev/null 2>&1; then
  curl -fsSL https://tailscale.com/install.sh | sh
fi
tailscale up --authkey "$TAILSCALE_AUTHKEY" --hostname "$HOSTNAME"

systemctl daemon-reload
systemctl unmask hostapd 2>/dev/null || true
systemctl enable pitm-ap-network hostapd dnsmasq nginx pitm-iptables pitm-portal-api pitm-mitm pitm-heartbeat
systemctl restart pitm-ap-network
systemctl restart dnsmasq nginx pitm-portal-api pitm-iptables
systemctl restart hostapd
systemctl restart pitm-mitm pitm-heartbeat

# Refresh CA into portal after mitm start (both PEM and DER)
sleep 3
MITM_BIN="$MITM_BIN" bash "$INSTALL_DIR/ensure-ca.sh" || warn "ensure-ca post-mitm failed"


# Watchdog timer every 2 minutes
cat > /etc/systemd/system/pitm-watchdog.service <<EOF
[Unit]
Description=PITM watchdog
[Service]
Type=oneshot
EnvironmentFile=$CONF_DIR/config.env
ExecStart=/bin/bash $INSTALL_DIR/watchdog.sh
EOF
cat > /etc/systemd/system/pitm-watchdog.timer <<EOF
[Unit]
Description=PITM watchdog timer
[Timer]
OnBootSec=2min
OnUnitActiveSec=2min
[Install]
WantedBy=timers.target
EOF
systemctl enable pitm-watchdog.timer
systemctl start pitm-watchdog.timer

# Portal template selected in config.env
[[ "$PORTAL_TEMPLATE" =~ ^[A-Za-z0-9_-]+$ ]] || die "PORTAL_TEMPLATE contains invalid characters"
TEMPLATE_FILE="$SCRIPT_DIR/portal/templates/${PORTAL_TEMPLATE}.html"
if [[ ! -f "$TEMPLATE_FILE" ]]; then
  warn "Portal template not found: $TEMPLATE_FILE; using portal/index.html"
  TEMPLATE_FILE="$SCRIPT_DIR/portal/index.html"
fi
[[ -f "$TEMPLATE_FILE" ]] || die "Fallback portal file not found: $TEMPLATE_FILE"
cp "$TEMPLATE_FILE" /var/www/pitm/index.html
cp "$SCRIPT_DIR/portal/portal.js" /var/www/pitm/portal.js 2>/dev/null || true
cp "$INSTALL_DIR/burn.sh" /opt/pitm/burn.sh 2>/dev/null || true
chmod +x /opt/pitm/burn.sh /opt/pitm/watchdog.sh 2>/dev/null || true

info "=========================================="
info "Deploy complete"
info "Pi ID / hostname : $HOSTNAME"
info "Worker           : $WORKER_URL"
info "Config           : $CONF_DIR/config.env"
info "SSH via Tailscale once online: ssh root@${HOSTNAME}  (or Tailscale IP)"
info "=========================================="
