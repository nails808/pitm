# Harvest Stack

```
app/      React + Vite PWA console (replaces Electron)
pi/       Raspberry Pi rogue AP + mitmproxy
worker/   Cloudflare Worker + D1 API
```

## Console (PWA)
```bash
cd app
npm install
npm run dev
```
Deploy on Vercel with **Root Directory = `app`**. See `app/GUIDE.md`.

## Worker
See `worker/GUIDE.md`.

## Pi
See `pi/GUIDE.md` — `sudo bash setup.sh` then Tailscale.

Authorized red-team / lab use only.
