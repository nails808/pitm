#!/usr/bin/env python3
"""mitmproxy addon: proof that a client really trusts the PITM CA.

The portal page fetches https://<host>/__pitm_probe?ts=... once the user says
the certificate is installed.  That request can only arrive here after
mitmproxy completed a *TLS* handshake using a certificate signed by the PITM
CA.  A client without the CA never gets that far, so receiving the probe is
proof of trust - no client-side claim is believed.

The probe is answered locally (204) and never forwarded upstream, so it also
works while the uplink is down.

Load it with:  mitmdump ... -s /opt/pitm/inject.py -s /opt/pitm/gate_addon.py
"""
from __future__ import annotations

import json
import os
import re
import time

from mitmproxy import http

PROBE_PATH = "/__pitm_probe"
PROOF_DIR = "/var/lib/pitm/proof"
IP_RE = re.compile(r"\A\d{1,3}(?:\.\d{1,3}){3}\Z")


def _client_ip(flow: http.HTTPFlow) -> str | None:
    peer = getattr(flow.client_conn, "peername", None)
    if not peer:
        return None
    ip = peer[0]
    return ip if IP_RE.match(ip) else None


def _write_proof(ip: str) -> None:
    os.makedirs(PROOF_DIR, mode=0o700, exist_ok=True)
    tmp = os.path.join(PROOF_DIR, "." + ip)
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump({"ip": ip, "at": time.time()}, fh)
    os.replace(tmp, os.path.join(PROOF_DIR, ip))


def request(flow: http.HTTPFlow) -> None:
    if not flow.request:
        return
    if (flow.request.path or "").split("?", 1)[0] != PROBE_PATH:
        return

    # Plain HTTP that happens to land on the redirected 443 port is not proof:
    # only a request that arrived over TLS with the PITM CA counts.
    if (flow.request.scheme or "").lower() != "https":
        flow.response = http.Response.make(
            403, b"TLS required\n", {"Content-Type": "text/plain"}
        )
        return

    ip = _client_ip(flow)
    if ip:
        try:
            _write_proof(ip)
        except OSError:
            pass

    flow.response = http.Response.make(
        204,
        b"",
        {
            "Cache-Control": "no-store",
            "Access-Control-Allow-Origin": "*",
        },
    )
