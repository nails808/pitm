# PITM

Transparent MITM fleet: rogue Pi AP + Worker ingest + PWA console.

```
app/      React + Vite PWA console
pi/       Raspberry Pi deploy (AP, mitm, captive portal, SD overlay)
worker/   Cloudflare Worker + D1 API
```

## Console
```bash
cd app && npm install && npm run dev
```
Vercel: root directory `app`.

## Pi
```bash
sudo bash setup.sh
sudo tailscale up
```
Default SSH user: `pitm` / `Phoenix3398!` (passwordless sudo).

SD overlay: `./make-sd-image.sh`

## Worker
See `worker/GUIDE.md`.

Lab / authorized use only.
