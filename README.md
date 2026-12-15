## Install

```bash
curl -fsSL https://github.com/nails808/pitm/releases/latest/download/install.sh -o install.sh
chmod +x install.sh
# download config (optional)
curl -fsSL https://github.com/nails808/pitm/releases/latest/download/config.env -o config.env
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
PORTAL_TEMPLATE=“default”
TAILSCALE_AUTHKEY="<change-me>"
```

Lab / authorized use only.
