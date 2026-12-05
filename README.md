# Harvest Stack

Large-scale rogue AP + transparent mitmproxy harvest system.

```
pi/       → Raspberry Pi deploy (hostapd, mitmproxy, captive CA portal, heartbeat)
worker/   → Cloudflare Worker + D1 ingest/query API
app/      → Electron operator console
```

## Flow
1. Deploy Worker + D1 (`worker/GUIDE.md`)
2. Flash Pis and run `pi/setup.sh` on each (unique `pi-xxxxxxxx` ID)
3. `tailscale up` on each Pi
4. Run Electron console (`app/`) against the Worker

## Security note
Operator-controlled lab / authorized red-team use only. You own deployment and legal scope.
