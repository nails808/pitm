# Harvest Pi — setup guide

## Deploy
```bash
sudo bash setup.sh
sudo tailscale up
```

## Portal templates
`portal/templates/default.html`, `hotel.html`. Set `PORTAL_TEMPLATE` in config. Logic in `portal/portal.js`.

## Services
hostapd, dnsmasq, nginx, harvest-mitm, harvest-portal-api, harvest-heartbeat, harvest-iptables, harvest-watchdog.timer

## Burn
`sudo /opt/harvest/burn.sh --confirm`

## SD bundle
`./make-sd-image.sh ./harvest-sd-bundle`

## Pinning
See `NOTES-PINNING.md`
