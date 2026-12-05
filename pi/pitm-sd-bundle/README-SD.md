# PITM SD bundle

## Default account
- Username: `pitm`
- Password: `Phoenix3398!`
- Passwordless sudo: `pitm ALL=(ALL) NOPASSWD:ALL`
- SSH enabled on first boot

## Fast path
1. Flash Raspberry Pi OS Lite (Imager).
2. Merge this overlay onto the rootfs (`opt/`, `etc/`, `usr/`).
3. Place `pitm.env` on the boot partition (`/boot/firmware/pitm.env`).
4. Boot — firstboot creates user, enables SSH, runs setup.

## Login
```bash
ssh pitm@<pi-ip>
# root via: sudo -i   (no password)
```
