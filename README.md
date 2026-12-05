# PITM

Transparent MITM fleet: rogue Pi AP + Cloudflare Worker + PWA console.

```
app/      React + Vite PWA (auto-sync, themes, cookie/curl tools)
pi/       Raspberry Pi deploy + SD overlay
worker/   D1 API, 7-day retention cron, optional LiveHub DO
```

## Install (Pi)

```bash
curl -fsSL https://raw.githubusercontent.com/nails808/pitm/main/install.sh -o install.sh
chmod +x install.sh
sudo ./install.sh
```

## Console
```bash
cd app && npm install && npm run dev
```

## Pi (manual)
```bash
sudo bash setup.sh
sudo tailscale up
```
SSH: `pitm` / `Phoenix3398!` (passwordless sudo)

## Worker
See `worker/GUIDE.md`. Cron purges telemetry older than 7 days.

Lab / authorized use only.
