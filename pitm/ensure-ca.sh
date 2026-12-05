#!/usr/bin/env bash
# Ensure mitmproxy CA is present and published for the captive portal.
# Idempotent. Safe to call from setup, watchdog, or manually.
set -euo pipefail

MITM_DIR="${MITM_DIR:-/root/.mitmproxy}"
WWW_DIR="${WWW_DIR:-/var/www/pitm}"
MITM_BIN="${MITM_BIN:-$(command -v mitmdump 2>/dev/null || echo /root/.local/bin/mitmdump)}"
PEM="$MITM_DIR/mitmproxy-ca-cert.pem"
CRT="$WWW_DIR/ca.crt"
DER="$WWW_DIR/ca.der"

mkdir -p "$MITM_DIR" "$WWW_DIR"

generate_ca() {
  if [[ -x "$MITM_BIN" ]]; then
    # Force confdir and give mitmproxy enough time; kill cleanly after files appear.
    timeout --signal=INT 20 \
      env HOME=/root \
      "$MITM_BIN" --set confdir="$MITM_DIR" --mode transparent -p 19998 -q \
      >/dev/null 2>&1 || true
  fi
}

publish() {
  [[ -f "$PEM" ]] || return 1
  cp -f "$PEM" "$CRT"
  cp -f "$PEM" "$WWW_DIR/mitmproxy-ca-cert.pem"
  # DER required by many Android installers
  openssl x509 -in "$PEM" -outform DER -out "$DER" 2>/dev/null || return 1
  chmod 644 "$CRT" "$DER" "$WWW_DIR/mitmproxy-ca-cert.pem"
  return 0
}

# Already good?
if [[ -s "$CRT" && -s "$DER" ]]; then
  exit 0
fi

# Try publish existing PEM first
if [[ -s "$PEM" ]] && publish; then
  exit 0
fi

# Generate then publish
generate_ca
if publish; then
  exit 0
fi

# Last-resort self-signed CA so the portal never 404s (mitm will still
# replace it once mitmdump has run for real).
if [[ ! -s "$PEM" ]]; then
  openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$MITM_DIR/mitmproxy-ca.pem" \
    -out "$PEM" \
    -days 3650 \
    -subj "/O=PITM/CN=PITM Captive CA" \
    2>/dev/null || true
fi
publish || {
  echo "ensure-ca: failed to publish CA to $WWW_DIR" >&2
  exit 1
}
