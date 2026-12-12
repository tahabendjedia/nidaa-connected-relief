"""Lets phones on the same Wi-Fi or hotspot find the platform without typing its address.

Every 2 seconds the server sends a small UDP broadcast, "NIDAA <port>", on port 47800
to every local network it is on. The app listens on that port and uses the sender's
address as the server. Nothing personal is sent. Turn it off with NIDAA_DISCOVERY=0.
"""

import os
import socket
import threading
import time

DISCOVERY_PORT = 47800


def _broadcast_targets() -> set[str]:
    targets = {"255.255.255.255"}
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = info[4][0]
            if not ip.startswith("127."):
                targets.add(ip.rsplit(".", 1)[0] + ".255")  # hotspots and home Wi-Fi are /24
    except OSError:
        pass
    return targets


def _loop(api_port: int) -> None:
    payload = f"NIDAA {api_port}".encode()
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    targets, refreshed = _broadcast_targets(), time.monotonic()
    while True:
        if time.monotonic() - refreshed > 15:  # networks change (hotspot on/off)
            targets, refreshed = _broadcast_targets(), time.monotonic()
        for target in targets:
            try:
                sock.sendto(payload, (target, DISCOVERY_PORT))
            except OSError:
                pass
        time.sleep(2)


def start(api_port: int = 8000) -> None:
    if os.environ.get("NIDAA_DISCOVERY", "1") == "0":
        return
    threading.Thread(target=_loop, args=(api_port,), daemon=True, name="nidaa-discovery").start()
