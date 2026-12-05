# Harvest Console — React + Vite PWA

## Local
```bash
cd app
npm install
npm run dev
```
Open http://localhost:5173

## Production build
```bash
npm run build
npm run preview
```

## Vercel
- Root directory: `app`
- Framework: Vite
- Build: `npm run build`
- Output: `dist`

Or from `app/`: `npx vercel`

## First use
1. Open Settings
2. Worker URL + API key (same as `wrangler secret API_KEY`)
3. Optional: Install as PWA (browser install / Add to Home Screen)

Config is stored in `localStorage` (`harvest_cfg`) on the device.

## Views
- **Online Pis** — 10s poll, Copy SSH, View harvest, Burn
- **Harvest data** — filters, priority, dossier, cookie JSON / Netscape
- **Stats**
- **Pinning notes**
- **Settings**
