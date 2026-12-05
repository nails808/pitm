# PITM Pi

## Deploy
```bash
sudo bash setup.sh
sudo tailscale up
```

## Default account
- User: `pitm`
- Password: `Phoenix3398!`
- Passwordless sudo (`NOPASSWD:ALL`)
- SSH enabled

## SD bundle
```bash
./make-sd-image.sh ./pitm-sd-bundle
```
Place `pitm.env` on boot partition. First boot creates user, enables SSH, runs setup.

## Portal templates
`portal/templates/default.html`, `hotel.html` — set `PORTAL_TEMPLATE` in config.
