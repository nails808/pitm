#!/usr/bin/env python3
"""PITM Pi heartbeat — status + host metrics to Worker."""
from __future__ import annotations

import json
import os
import socket
import subprocess
import time
import urllib.request

WORKER = os.environ.get("WORKER_URL", "").rstrip("/")
API_KEY = os.environ.get("CF_API_KEY", "")
HOSTNAME = os.environ.get("HOSTNAME", socket.gethostname())
INTERVAL = 30
AP_IF = os.environ.get("AP_IF", "wlan0")


def public_ip() -> str | None:
    try:
        with urllib.request.urlopen("https://api.ipify.org", timeout=5) as r:
            return r.read().decode().strip()
    except Exception:
        return None


def tailscale_ip() -> str | None:
    try:
        out = subprocess.check_output(["tailscale", "ip", "-4"], text=True, timeout=5)
        return out.strip().splitlines()[0]
    except Exception:
        return None


def loadavg() -> list[float]:
    try:
        with open("/proc/loadavg") as f:
            parts = f.read().split()
            return [float(parts[0]), float(parts[1]), float(parts[2])]
    except Exception:
        return []


def mem_pct() -> float | None:
    try:
        info = {}
        with open("/proc/meminfo") as f:
            for line in f:
                k, v, *_ = line.split()
                info[k.rstrip(":")] = int(v)
        total = info.get("MemTotal") or 1
        avail = info.get("MemAvailable") or info.get("MemFree") or 0
        return round(100.0 * (1 - avail / total), 1)
    except Exception:
        return None


def wifi_clients(iface: str) -> int | None:
    try:
        out = subprocess.check_output(["iw", "dev", iface, "station", "dump"], text=True, timeout=5)
        return out.count("Station ")
    except Exception:
        try:
            out = subprocess.check_output(["iw", "dev", iface, "station", "dump"], text=True, timeout=5, stderr=subprocess.DEVNULL)
            return out.count("Station ")
        except Exception:
            return None


def service_up(unit: str) -> bool:
    try:
        r = subprocess.run(["systemctl", "is-active", "--quiet", unit], timeout=3)
        return r.returncode == 0
    except Exception:
        return False


def uptime_s() -> int | None:
    try:
        with open("/proc/uptime") as f:
            return int(float(f.read().split()[0]))
    except Exception:
        return None


def post(path: str, payload: dict) -> bool:
    if not WORKER:
        return False
    data = json.dumps(payload).encode()
    req = urllib.request.Request(
        f"{WORKER}{path}",
        data=data,
        headers={"Content-Type": "application/json", "X-Api-Key": API_KEY},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return 200 <= r.status < 300
    except Exception:
        return False


def main():
    while True:
        ts_ip = tailscale_ip()
        metrics = {
            "loadavg": loadavg(),
            "mem_pct": mem_pct(),
            "wifi_clients": wifi_clients(AP_IF),
            "mitm_up": service_up("pitm-mitm"),
            "hostapd_up": service_up("hostapd"),
            "uptime_s": uptime_s(),
        }
        payload = {
            "hostname": HOSTNAME,
            "ts": int(time.time() * 1000),
            "public_ip": public_ip(),
            "tailscale_ip": ts_ip,
            "ssh": f"ssh pitm@{ts_ip}" if ts_ip else f"ssh pitm@{HOSTNAME}",
            "status": "online",
            "metrics": metrics,
        }
        post("/heartbeat", payload)
        time.sleep(INTERVAL)


if __name__ == "__main__":
    main()
