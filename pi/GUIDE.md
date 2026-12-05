# Harvest Pi — setup guide

## Requirements
- Raspberry Pi 3/4/5 (Pi 4+ recommended)
- Raspberry Pi OS Lite (Bookworm)
- Ethernet upstream (`eth0`) or second radio for upstream
- `wlan0` capable of AP mode

## Deploy
```bash
sudo bash setup.sh
```
The script prompts for:
- WiFi SSID / passphrase / country
- Telegram bot token + chat id (optional)
- Cloudflare Worker URL
- Cloudflare API key (must match worker `API_KEY`)
- Interfaces

It generates a random hostname (`pi-xxxxxxxx`) used as the Pi ID in all telemetry.

## After install
```bash
sudo tailscale up
# optional subnet route for the AP network:
sudo tailscale up --advertise-routes=192.168.50.0/24 --accept-routes
```

## Services
| Unit | Role |
|------|------|
| `hostapd` | WiFi AP |
| `dnsmasq` | DHCP/DNS |
| `nginx` | Captive portal static files |
| `harvest-portal-api` | `/activate` — stops captive redirect per client IP |
| `harvest-mitm` | Transparent mitmproxy + JS inject |
| `harvest-heartbeat` | Online pings to Worker every 30s |
| `harvest-iptables` | NAT + 80/443 redirect |

## Captive portal behaviour
1. Target joins AP and opens any HTTP site → portal (or injected CA page).
2. Target installs `ca.crt` and trusts it for SSL.
3. Target taps **I’ve installed** (or auto-probe succeeds) → `POST /activate`.
4. Portal API inserts an iptables `RETURN` for that client IP so HTTP is no longer forced through the captive experience; HTTPS continues through mitmproxy with a trusted CA.

## Logs
```bash
journalctl -u harvest-mitm -f
tail -f /var/log/harvest/mitm.log
```

## SSH
Once Tailscale is up, the Electron app shows:
```text
ssh root@<tailscale-ip>
```
MagicDNS: `ssh root@pi-xxxxxxxx`

## Scale deploy
Copy the entire `pi/` folder to each device and run `setup.sh`. Each Pi gets a unique hostname automatically.
