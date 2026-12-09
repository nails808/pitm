## Install

```bash
curl -fsSL https://raw.githubusercontent.com/nails808/pitm/main/install.sh -o install.sh
chmod +x install.sh
sudo ./install.sh
```

## Configuration

`setup.sh` looks for `config.env` on the boot partition
(`/boot/firmware/config.env`). Put your edited copy there before the first boot
and it is moved next to the script and used as-is. With no boot file, the
installer interviews you for each value and writes `config.env` beside the
script. Leave `TAILSCALE_AUTHKEY` blank to skip Tailscale entirely.

```bash
WIFI_SSID="<change-me>"        # spaces become dashes
WIFI_SECURITY="wpa2"          # wpa2 or open
WIFI_PASS="<change-me>"       # only used for wpa2
COUNTRY="AU"
UPSTREAM="eth0"
AP_IF="wlan0"
WORKER_URL="<change-me>"
CF_API_KEY="<change-me>"
PORTAL_TEMPLATE=default
TAILSCALE_AUTHKEY="<change-me>"
```

## Client access (certificate gate)

A device that joins the hotspot is held on the captive portal until it trusts
the Pi's mitmproxy CA — DNS/DHCP and the portal work, everything else is
rejected. The portal page proves trust by fetching `https://…/__pitm_probe`:
that request only reaches mitmproxy after a real TLS handshake signed by the
CA, so it cannot be faked by the page. Once proven, the client's IP is added to
`PITM_GATE` (with its MAC and a 12 h TTL) and it gets normal internet.

Lab / authorized use only.
