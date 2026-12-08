#!/usr/bin/env python3
"""PITM captive portal API and client gate.

A client is let onto the network only after it proves it trusts the PITM CA.
The proof is written by gate_addon.py: the probe request can only reach
mitmproxy after a successful TLS handshake signed by that CA, so a client that
merely *says* it installed the certificate gets nothing.

Endpoints (proxied by nginx from the portal):
  GET  /status    -> {ip, activated, trusted, ts}
  POST /activate  -> 200 only when a fresh trust proof exists for the caller
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

STATE_DIR = "/var/lib/pitm"
ACTIVATED_FILE = os.path.join(STATE_DIR, "activated_ips.json")
PROOF_DIR = os.path.join(STATE_DIR, "proof")
GATE_SCRIPT = "/opt/pitm/iptables-pitm.sh"

AP_IF = os.environ.get("AP_IF", "wlan0")
AP_SUBNET = os.environ.get("AP_SUBNET", "192.168.50")
GATE_TTL = int(os.environ.get("GATE_TTL", "43200"))     # 12h, matches the DHCP lease
PROOF_TTL = int(os.environ.get("PROOF_TTL", "180"))     # seconds a probe stays valid

IP_RE = re.compile(r"\A\d{1,3}(?:\.\d{1,3}){3}\Z")
MAC_RE = re.compile(r"\b([0-9a-f]{2}(?::[0-9a-f]{2}){5})\b")

os.makedirs(STATE_DIR, exist_ok=True)
os.makedirs(PROOF_DIR, exist_ok=True)


def _write_atomic(path: str, data: str, mode: int = 0o600) -> None:
    tmp = f"{path}.tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write(data)
    os.chmod(tmp, mode)
    os.replace(tmp, path)


def load_activated() -> dict[str, dict]:
    """Map client IP -> {"mac": str, "exp": int}; accepts the legacy list format.

    Legacy entries (old ``["ip", ...]`` list, or an entry without "exp") inherit
    an expiry of ``mtime + GATE_TTL``.  Using the file mtime keeps that expiry
    stable, so repeated reads cannot roll the grant forward forever;
    restore_all() then writes the canonical dict form once.
    """
    try:
        with open(ACTIVATED_FILE, encoding="utf-8") as fh:
            data = json.load(fh)
        legacy_exp = int(os.stat(ACTIVATED_FILE).st_mtime) + GATE_TTL
    except Exception:
        return {}
    if isinstance(data, list):
        data = {ip: {} for ip in data if isinstance(ip, str)}
    if not isinstance(data, dict):
        return {}
    out: dict[str, dict] = {}
    for ip, meta in data.items():
        if not isinstance(ip, str):
            continue
        if not isinstance(meta, dict):
            meta = {}
        if not meta.get("exp"):
            meta = {**meta, "exp": legacy_exp}
        out[ip] = meta
    return out


def save_activated(entries: dict[str, dict]) -> None:
    _write_atomic(ACTIVATED_FILE, json.dumps(entries, sort_keys=True))


def client_mac(ip: str) -> str:
    try:
        out = subprocess.run(
            ["ip", "neigh", "show", ip, "dev", AP_IF],
            capture_output=True, text=True, timeout=3,
        ).stdout
    except Exception:
        return ""
    match = MAC_RE.search(out.lower())
    return match.group(1) if match else ""


def proof_age(ip: str) -> float | None:
    if not IP_RE.match(ip):
        return None
    try:
        return time.time() - os.stat(os.path.join(PROOF_DIR, ip)).st_mtime
    except OSError:
        return None


def consume_proof(ip: str) -> None:
    try:
        os.unlink(os.path.join(PROOF_DIR, ip))
    except OSError:
        pass


def grant_valid(ip: str, meta: dict) -> bool:
    """A grant is valid while it has not expired and the MAC still matches.

    The MAC check is skipped when the neighbour is unknown (e.g. right after a
    reboot, before the client has spoken) so grants survive a cold boot.
    """
    try:
        if int(meta.get("exp") or 0) <= int(time.time()):
            return False
    except (TypeError, ValueError):
        return False
    mac = meta.get("mac") or ""
    if mac:
        current = client_mac(ip)
        if current and current != mac:
            return False
    return True


def active_ips() -> dict[str, dict]:
    return {ip: meta for ip, meta in load_activated().items() if grant_valid(ip, meta)}


def apply_gate() -> bool:
    try:
        res = subprocess.run([GATE_SCRIPT, "gate"], capture_output=True, timeout=25)
        return res.returncode == 0
    except Exception:
        return False


def mark_ip(ip: str) -> bool:
    if not IP_RE.match(ip) or not ip.startswith(AP_SUBNET + "."):
        return False
    entries = load_activated()
    meta = entries.get(ip, {})
    # Bind the grant to the device so a recycled DHCP lease cannot inherit it.
    meta["mac"] = client_mac(ip) or meta.get("mac", "")
    meta["exp"] = int(time.time()) + GATE_TTL
    entries[ip] = meta
    save_activated(entries)
    return apply_gate()


def restore_all() -> int:
    """Drop expired/reassigned grants, then rebuild the gate chains from disk."""
    kept = active_ips()
    # Always write the canonical {ip: {"mac", "exp"}} form once at startup, so
    # a legacy list is migrated (and its inherited expiry frozen) on upgrade.
    save_activated(kept)
    apply_gate()
    return len(kept)


class Handler(BaseHTTPRequestHandler):
    server_version = "pitm-gate"
    sys_version = ""

    def log_message(self, fmt, *args):  # keep the journal quiet
        pass

    def _client(self) -> str:
        return (self.headers.get("X-Real-IP") or self.client_address[0] or "").strip()

    def _send(self, code: int, payload: dict) -> None:
        body = json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.end_headers()

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        ip = self._client()
        if path in ("/status", "/"):
            age = proof_age(ip)
            entries = load_activated()
            activated = ip in entries and grant_valid(ip, entries[ip])
            self._send(200, {
                "ip": ip,
                "activated": activated,
                "trusted": age is not None and age <= PROOF_TTL,
                "ts": int(time.time()),
            })
            return
        self._send(404, {"ok": False, "error": "not found"})

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        ip = self._client()

        length = int(self.headers.get("Content-Length") or 0)
        if length:
            self.rfile.read(min(length, 65536))

        if path != "/activate":
            self._send(404, {"ok": False, "error": "not found"})
            return

        entries = load_activated()
        if ip in entries and grant_valid(ip, entries[ip]):
            self._send(200, {"ok": True, "ip": ip, "activated": True})
            return

        age = proof_age(ip)
        if age is None or age > PROOF_TTL:
            self._send(403, {
                "ok": False,
                "ip": ip,
                "activated": False,
                "reason": "certificate not trusted yet",
            })
            return

        consume_proof(ip)
        if mark_ip(ip):
            self._send(200, {"ok": True, "ip": ip, "activated": True})
        else:
            self._send(500, {"ok": False, "ip": ip, "error": "could not apply gate rules"})


if __name__ == "__main__":
    restored = restore_all()
    print(f"gate: {restored} activated client(s) restored", flush=True)
    HTTPServer(("127.0.0.1", 8090), Handler).serve_forever()
