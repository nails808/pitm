#!/usr/bin/env bash
# uninstall.sh — undo everything pitm/setup.sh installed, leaving a usable Pi.
#
# Safe defaults: the PITM units, firewall gate, portal, config and data are
# removed, but you keep SSH access, the `pitm` user, Tailscale and the apt
# packages, so a remote session is never cut off.  Use the flags below to
# remove those too.
#
#   sudo bash uninstall.sh --confirm
#   sudo bash uninstall.sh --confirm --purge-user --purge-ca --purge-packages
#   sudo bash uninstall.sh --dry-run
#
set -euo pipefail

CONF_DIR="/etc/pitm"
INSTALL_DIR="/opt/pitm"
DATA_DIR="/var/lib/pitm"
WWW_DIR="/var/www/pitm"
LOG_DIR="/var/log/pitm"
MITM_DIR="/root/.mitmproxy"
NGINX_SITE="/etc/nginx/sites-available/pitm-portal"
NGINX_LINK="/etc/nginx/sites-enabled/pitm-portal"
UNIT_DIR="/etc/systemd/system"
UNITS=(
  pitm-ap-network.service
  pitm-iptables.service
  pitm-mitm.service
  pitm-portal-api.service
  pitm-heartbeat.service
  pitm-watchdog.service
  pitm-watchdog.timer
)

RED='\033[0;31m'; GRN='\033[0;32m'; YLW='\033[1;33m'; NC='\033[0m'
info(){ echo -e "${GRN}[+]${NC} $*"; }
warn(){ echo -e "${YLW}[!]${NC} $*"; }
die(){ echo -e "${RED}[x]${NC} $*"; exit 1; }

usage() {
  cat <<'EOF'
usage: sudo bash uninstall.sh --confirm [options]

  --confirm             make changes (required unless --dry-run)
  --dry-run, -n         show what would be done, change nothing
  --purge-user          delete the `pitm` user, home and sudoers entry
  --purge-ssh           disable sshd and remove /boot/ssh (cuts remote access)
  --purge-ca            delete /root/.mitmproxy (the mitmproxy CA)
  --purge-packages      remove mitmproxy + hostapd/dnsmasq apt packages
  --remove-tailscale    log out of Tailscale and uninstall it
  --restore-hostname N  set the hostname back to N
  -h, --help            show this help

Default (no flags) keeps SSH, the pitm user, Tailscale and all packages.
EOF
}

CONFIRM=0; DRY=0; PURGE_USER=0; PURGE_SSH=0; PURGE_CA=0
PURGE_PKGS=0; REMOVE_TS=0; RESTORE_HOSTNAME=""

while (($#)); do
  case "$1" in
    --confirm) CONFIRM=1 ;;
    --dry-run|-n) DRY=1 ;;
    --purge-user) PURGE_USER=1 ;;
    --purge-ssh) PURGE_SSH=1 ;;
    --purge-ca) PURGE_CA=1 ;;
    --purge-packages) PURGE_PKGS=1 ;;
    --remove-tailscale) REMOVE_TS=1 ;;
    --restore-hostname)
      shift
      RESTORE_HOSTNAME="${1:-}"
      [[ -n "$RESTORE_HOSTNAME" ]] || die "--restore-hostname needs a name"
      ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
  shift
done

[[ $EUID -eq 0 ]] || die "run as root: sudo bash $0 --confirm"
if [[ $CONFIRM -eq 0 && $DRY -eq 0 ]]; then
  usage
  exit 1
fi

if [[ -n "$RESTORE_HOSTNAME" ]]; then
  [[ "$RESTORE_HOSTNAME" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$ ]] \
    || die "invalid hostname: $RESTORE_HOSTNAME"
fi

# ---------------------------------------------------------------------------
# Read the installed config before deleting it
# ---------------------------------------------------------------------------
AP_IF="wlan0"; UPSTREAM="eth0"; AP_IP="192.168.50.1"
MITM_PORT="8080"; PORTAL_PORT="8081"
PITM_HOST=""
if [[ -r "$CONF_DIR/config.env" ]]; then
  # shellcheck disable=SC1091
  source "$CONF_DIR/config.env" || true
  PITM_HOST="${HOSTNAME:-}"
fi
AP_IF="${AP_IF:-wlan0}"
UPSTREAM="${UPSTREAM:-eth0}"
AP_IP="${AP_IP:-192.168.50.1}"
MITM_PORT="${MITM_PORT:-8080}"
PORTAL_PORT="${PORTAL_PORT:-8081}"

HAD_HOSTAPD_CONF=0; [[ -f /etc/hostapd/hostapd.conf ]] && HAD_HOSTAPD_CONF=1
HAD_DNSMASQ_CONF=0; [[ -f /etc/dnsmasq.d/pitm.conf ]] && HAD_DNSMASQ_CONF=1

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
run() {
  if [[ $DRY -eq 1 ]]; then printf '  [dry] %s\n' "$*"; else "$@"; fi
}
run_quiet() {
  if [[ $DRY -eq 1 ]]; then printf '  [dry] %s\n' "$*"; else "$@" >/dev/null 2>&1 || true; fi
}
ensure_hosts_entry() {
  grep -qE "^[^#]*[[:space:]]$1([[:space:]]|$)" /etc/hosts 2>/dev/null \
    || echo "127.0.1.1 $1" >> /etc/hosts
}

info "Uninstalling PITM (interface $AP_IF, upstream $UPSTREAM)"
[[ $DRY -eq 1 ]] && warn "dry run — nothing will be changed"

# ---------------------------------------------------------------------------
# 1. Stop units — timer first so the watchdog cannot restart anything
# ---------------------------------------------------------------------------
info "Stopping PITM units"
run_quiet systemctl stop pitm-watchdog.timer
run_quiet systemctl stop pitm-watchdog.service
for u in pitm-heartbeat.service pitm-portal-api.service pitm-mitm.service \
         pitm-iptables.service pitm-ap-network.service; do
  run_quiet systemctl stop "$u"
done
[[ $HAD_HOSTAPD_CONF -eq 1 ]] && run_quiet systemctl stop hostapd
[[ $HAD_DNSMASQ_CONF -eq 1 ]] && run_quiet systemctl stop dnsmasq

# ---------------------------------------------------------------------------
# 2. Firewall: remove the gate chains, redirects and saved rules
# ---------------------------------------------------------------------------
info "Removing firewall gate and redirects"
if [[ $DRY -eq 1 ]]; then
  echo "  [dry] iptables-pitm.sh stop; delete PITM_GATE / PITM_NAT and 80/443 redirects"
  echo "  [dry] rewrite /etc/iptables/rules.v4 from the cleaned ruleset"
else
  if [[ -x "$INSTALL_DIR/iptables-pitm.sh" ]]; then
    env AP_IF="$AP_IF" UPSTREAM="$UPSTREAM" MITM_PORT="$MITM_PORT" \
      PORTAL_PORT="$PORTAL_PORT" "$INSTALL_DIR/iptables-pitm.sh" stop \
      >/dev/null 2>&1 || true
  fi
  if command -v iptables >/dev/null 2>&1; then
    while iptables -D FORWARD -i "$AP_IF" -j PITM_GATE 2>/dev/null; do :; done
    while iptables -t nat -D PREROUTING -i "$AP_IF" -j PITM_NAT 2>/dev/null; do :; done
    iptables -F PITM_GATE 2>/dev/null || true
    iptables -X PITM_GATE 2>/dev/null || true
    iptables -t nat -F PITM_NAT 2>/dev/null || true
    iptables -t nat -X PITM_NAT 2>/dev/null || true
    while iptables -t nat -D PREROUTING -i "$AP_IF" -p tcp --dport 443 \
            -j REDIRECT --to-port "$MITM_PORT" 2>/dev/null; do :; done
    while iptables -t nat -D PREROUTING -i "$AP_IF" -p tcp --dport 80 \
            -j REDIRECT --to-port "$PORTAL_PORT" 2>/dev/null; do :; done
    while iptables -t nat -D PREROUTING -i "$AP_IF" -p tcp --dport 80 \
            -j REDIRECT --to-port "$MITM_PORT" 2>/dev/null; do :; done
    iptables -t nat -D POSTROUTING -o "$UPSTREAM" -j MASQUERADE 2>/dev/null || true
    iptables -D INPUT -i "$AP_IF" -p udp --dport 443 -j DROP 2>/dev/null || true
    iptables -D FORWARD -i "$AP_IF" -p udp --dport 443 -j DROP 2>/dev/null || true
    mkdir -p /etc/iptables
    iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
    command -v netfilter-persistent >/dev/null 2>&1 \
      && netfilter-persistent save >/dev/null 2>&1 || true
  fi
fi

# ---------------------------------------------------------------------------
# 3. Remove systemd units and drop-ins
# ---------------------------------------------------------------------------
info "Removing systemd units"
for u in "${UNITS[@]}"; do
  run_quiet systemctl disable "$u"
done
for u in "${UNITS[@]}"; do
  run rm -f "$UNIT_DIR/$u"
done
run rm -f "$UNIT_DIR/hostapd.service.d/pitm-ap.conf" \
          "$UNIT_DIR/dnsmasq.service.d/pitm-ap.conf"
run_quiet rmdir "$UNIT_DIR/hostapd.service.d" "$UNIT_DIR/dnsmasq.service.d"
run_quiet systemctl daemon-reload
run_quiet systemctl reset-failed

# ---------------------------------------------------------------------------
# 4. Portal, config, data, logs
# ---------------------------------------------------------------------------
info "Removing portal, config and data"
run rm -rf "$CONF_DIR" "$INSTALL_DIR" "$DATA_DIR" "$WWW_DIR" "$LOG_DIR"
run rm -f /etc/dnsmasq.d/pitm.conf /etc/hostapd/hostapd.conf
run rm -f "/etc/systemd/network/10-pitm-$AP_IF.link"

# hostapd default file was generated by setup.sh
if [[ -f /etc/default/hostapd ]]; then
  run sed -i '/^DAEMON_CONF="\/etc\/hostapd\/hostapd\.conf"$/d' /etc/default/hostapd
fi

# ---------------------------------------------------------------------------
# 5. Restore nginx, dnsmasq, hostapd and the AP interface
# ---------------------------------------------------------------------------
info "Restoring nginx"
run rm -f "$NGINX_LINK" "$NGINX_SITE"
if [[ -f /etc/nginx/sites-available/default ]]; then
  run ln -sf /etc/nginx/sites-available/default /etc/nginx/sites-enabled/default
fi
if [[ $DRY -eq 1 ]]; then
  run nginx -t
elif nginx -t >/dev/null 2>&1; then
  if systemctl is-active --quiet nginx 2>/dev/null; then
    run_quiet systemctl reload nginx
  fi
else
  warn "nginx config test failed — check /etc/nginx before reloading"
fi

[[ $HAD_DNSMASQ_CONF -eq 1 ]] && run_quiet systemctl disable dnsmasq
[[ $HAD_HOSTAPD_CONF -eq 1 ]] && run_quiet systemctl disable hostapd

if command -v nmcli >/dev/null 2>&1 && systemctl is-active --quiet NetworkManager 2>/dev/null; then
  run_quiet nmcli device set "$AP_IF" managed yes
fi
if command -v ip >/dev/null 2>&1 && [[ -e "/sys/class/net/$AP_IF" ]]; then
  run_quiet ip address del "$AP_IP/24" dev "$AP_IF"
fi
if [[ -f /etc/dhcpcd.conf ]]; then
  run sed -i "\#^denyinterfaces ${AP_IF}\$#d" /etc/dhcpcd.conf
fi

# ---------------------------------------------------------------------------
# 6. sysctl / hostname
# ---------------------------------------------------------------------------
info "Reverting sysctl and hostname"
run rm -f /etc/sysctl.d/99-pitm.conf
run_quiet sysctl --system

if [[ -n "$RESTORE_HOSTNAME" ]]; then
  run hostnamectl set-hostname "$RESTORE_HOSTNAME" \
    || warn "hostnamectl failed — set the hostname manually"
  if [[ -n "$PITM_HOST" && -f /etc/hosts ]]; then
    run sed -i "\#^127\.0\.1\.1 ${PITM_HOST}\$#s#.*#127.0.1.1 ${RESTORE_HOSTNAME}#" /etc/hosts \
      || warn "could not update /etc/hosts"
  fi
  run ensure_hosts_entry "$RESTORE_HOSTNAME" || true
else
  # Leave hostname + /etc/hosts alone: removing the 127.0.1.1 entry while the
  # hostname still resolves to it makes sudo print "unable to resolve host".
  [[ -n "$PITM_HOST" ]] && \
    warn "hostname left as $PITM_HOST (use --restore-hostname NAME to change it)"
fi

# ---------------------------------------------------------------------------
# 7. Optional purges
# ---------------------------------------------------------------------------
if [[ $PURGE_CA -eq 1 ]]; then
  info "Removing mitmproxy CA"
  run rm -rf "$MITM_DIR"
fi

if [[ $PURGE_USER -eq 1 ]]; then
  info "Removing the pitm user"
  if id pitm >/dev/null 2>&1; then
    if [[ "${SUDO_USER:-}" == "pitm" || "$(id -un)" == "pitm" ]]; then
      warn "not deleting user pitm: you are logged in as pitm"
      warn "log in as another sudo user (or the console) and re-run --purge-user"
    else
      run userdel -r pitm \
        || warn "userdel failed — log the pitm user out and retry"
      if ! id pitm >/dev/null 2>&1; then
        run rm -f /etc/sudoers.d/010-pitm
      fi
    fi
  else
    run rm -f /etc/sudoers.d/010-pitm
  fi
fi

if [[ $PURGE_SSH -eq 1 ]]; then
  warn "Disabling SSH — remote access will be lost"
  run_quiet systemctl disable --now ssh
  run_quiet systemctl disable --now sshd
  run rm -f /boot/ssh /boot/firmware/ssh
fi

if [[ $PURGE_PKGS -eq 1 ]]; then
  info "Removing mitmproxy and AP packages"
  run_quiet pipx uninstall mitmproxy
  run_quiet apt-get purge -y hostapd dnsmasq
  run_quiet apt-get autoremove -y
fi

if [[ $REMOVE_TS -eq 1 ]]; then
  warn "Removing Tailscale — remote access may be lost"
  run_quiet tailscale down
  run_quiet apt-get purge -y tailscale
  run rm -f /etc/apt/sources.list.d/tailscale.list \
            /usr/share/keyrings/tailscale-archive-keyring.gpg
fi

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------
info "Uninstall complete"
kept=()
[[ $PURGE_SSH -eq 0 ]] && kept+=("SSH")
[[ $PURGE_USER -eq 0 ]] && kept+=("pitm user")
[[ $REMOVE_TS -eq 0 ]] && kept+=("Tailscale")
[[ $PURGE_PKGS -eq 0 ]] && kept+=("apt packages")
[[ $PURGE_CA -eq 0 ]] && kept+=("mitmproxy CA")
if ((${#kept[@]})); then
  echo "  Kept:     ${kept[*]}"
fi
echo "  Removed:  services, firewall gate, portal, config, data, logs"
if [[ $DRY -eq 0 ]]; then
  echo "  A reboot is recommended to clear the AP interface and hostapd state."
fi
