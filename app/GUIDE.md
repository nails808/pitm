# Harvest Console (Electron)

## Dev run
```bash
cd app
npm install
npm start
```

## Production build
```bash
npm run dist
```
Artifacts land in `app/dist/`.

## First launch
1. Open **Settings**
2. Paste Worker URL and API key (same `API_KEY` secret as the Worker)
3. Save → **Online Pis** will poll every 10s

## Features
- Live Pi list with online/offline (90s heartbeat window)
- Copy SSH command (`ssh root@<tailscale-ip>`)
- Filter harvest by site / pi / tid / type / time / free text
- Copy cookies JSON from current result set
- Stats aggregation
