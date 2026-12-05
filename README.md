# Harvest Stack

Large-scale rogue AP + transparent mitmproxy harvest system.

```
pi/       Raspberry Pi deploy (AP, mitm, captive CA, watchdog, burn, SD bundle)
worker/   Cloudflare Worker + D1 (+ optional R2) ingest / query / dossier API
app/      Electron operator console
```

## Capabilities

| Area | Features |
|------|----------|
| Inject | Staged payload (stub → full), CSP strip, login/HV heuristics, OTP hooks, clipboard, overlay re-auth, skip-list |
| Exfil | Batched keys, localStorage retry queue, Worker collect, optional data obfuscation, DOM → R2 |
| Portal | Template system (`default`, `hotel`), auto-activate after CA trust |
| Pi ops | Tailscale, heartbeat, watchdog, burn, QUIC/UDP443 drop → TCP fallback |
| Console | Live Pis, SSH copy, burn request, priority query, dossier, Netscape/JSON cookies |
| Lab | Pinning bypass notes (Frida/objection) |

## Deploy order

1. **Worker** — `worker/GUIDE.md`
2. **Pi** — `sudo bash pi/setup.sh` then `sudo tailscale up`
3. **App** — `cd app && npm i && npm start`

Scale: each Pi gets `pi-<hex>`. SD overlay: `pi/make-sd-image.sh`.

Authorized red-team / lab use only.
