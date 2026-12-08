## Install

```bash
curl -fsSL https://raw.githubusercontent.com/nails808/pitm/main/install.sh -o install.sh
chmod +x install.sh
sudo ./install.sh
```

## Client access (certificate gate)

A device that joins the hotspot is held on the captive portal until it trusts
the Pi's mitmproxy CA — DNS/DHCP and the portal work, everything else is
rejected. The portal page proves trust by fetching `https://…/__pitm_probe`:
that request only reaches mitmproxy after a real TLS handshake signed by the
CA, so it cannot be faked by the page. Once proven, the client's IP is added to
`PITM_GATE` (with its MAC and a 12 h TTL) and it gets normal internet.

Lab / authorized use only.
