#!/usr/bin/env python3
"""Periodic Pi heartbeat + optional Telegram alert on first online."""
from __future__ import annotations

import json
import os
import socket
import time
import urllib.request

WORKER = os.environ.get("WORKER_URL", "").rstrip("/")
API_KEY = os.environ.get("CF_API_KEY", "")
HOSTNAME = os.environ.get("HOSTNAME", socket.gethostname())
TG_TOKEN = os.environ.get("TG_TOKEN", "")
TG_CHAT = os.environ.get("TG_CHAT", "")
INTERVAL = 30


def public_ip() -> str | None:
    try:
        with urllib.request.urlopen("https://api.ipify.org", timeout=5) as r:
            return r.read().decode().strip()
    except Exception:
        return None


def tailscale_ip() -> str | None:
    try:
        import subprocess
        out = subprocess.check_output(["tailscale", "ip", "-4"], text=True, timeout=5)
        return out.strip().splitlines()[0]
    except Exception:
        return None


def post(path: str, payload: dict) -> bool:
    if not WORKER:
        return False
    data = json.dumps(payload).encode()
    req = urllib.request.Request(
        f"{WORKER}{path}",
        data=data,
        headers={
            "Content-Type": "application/json",
            "X-Api-Key": API_KEY,
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return 200 <= r.status < 300
    except Exception:
        return False


def telegram(msg: str) -> None:
    if not TG_TOKEN or not TG_CHAT:
        return
    try:
        url = f"https://api.telegram.org/bot{TG_TOKEN}/sendMessage"
        data = json.dumps({"chat_id": TG_CHAT, "text": msg}).encode()
        req = urllib.request.Request(url, data=data, headers={"Content-Type": "application/json"})
        urllib.request.urlopen(req, timeout=10)
    except Exception:
        pass


def main():
    first = True
    while True:
        ts_ip = tailscale_ip()
        payload = {
            "hostname": HOSTNAME,
            "ts": int(time.time() * 1000),
            "public_ip": public_ip(),
            "tailscale_ip": ts_ip,
            "ssh": f"ssh root@{ts_ip}" if ts_ip else f"ssh root@{HOSTNAME}",
            "status": "online",
        }
        ok = post("/heartbeat", payload)
        if first and ok:
            telegram(f"Harvest Pi online: {HOSTNAME}\nTailscale: {ts_ip or 'n/a'}\n{payload['ssh']}")
            first = False
        time.sleep(INTERVAL)


if __name__ == "__main__":
    main()
