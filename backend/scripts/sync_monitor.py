"""Watch the traffic between the phones and the platform, live.

A small relay: phones talk to this script, it forwards every request unchanged to
the real backend and prints what happened. Standard library only.

    python scripts/sync_monitor.py                      # listen on :8080, forward to 127.0.0.1:8000
    python scripts/sync_monitor.py --port 8080 --target http://127.0.0.1:8000 --announce

Point a phone at it: long-press "نداء" on home and enter http://<pc-ip>:8080.
With --announce the script also broadcasts "NIDAA 8080" on the local network, so a
phone whose saved address doesn't answer switches to the monitor by itself.

What it prints, per request: time, phone address, method and path, status, duration.
For /mesh/sync it also shows each envelope sent (short id, priority, hops, expiry),
what the server accepted or rejected (with the reason) and the receipts sent back.
The sealed SOS body is never opened: only the platform can read it.
Every exchange is also appended as one JSON line to sync_monitor.jsonl.
A phone that stops talking for 30 s is reported as silent.
"""

import argparse
import json
import socket
import threading
import time
import urllib.error
import urllib.request
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SILENT_AFTER_S = 30
DISCOVERY_PORT = 47800

last_seen: dict[str, float] = {}
silent: set[str] = set()
lock = threading.Lock()
log_file = None
args = None


def now() -> str:
    return datetime.now().strftime("%H:%M:%S")


def short(message_id: str) -> str:
    return (message_id or "?")[:8]


def describe_sync(req_body: bytes, resp_body: bytes) -> list[str]:
    lines = []
    try:
        req = json.loads(req_body or b"{}")
    except ValueError:
        return ["    request body is not JSON"]
    envs = req.get("envelopes", [])
    lines.append(f"    sent {len(envs)} envelope(s), since={req.get('since', 0)}")
    for e in envs:
        exp = e.get("exp")
        left = f"{(exp - time.time()) / 3600:.0f} h left" if isinstance(exp, (int, float)) else "no exp"
        lines.append(
            f"      up  {short(e.get('id'))}  kind={e.get('k')}  p={e.get('p')}  hops={e.get('h')}  "
            f"{left}  sealed={len(e.get('b', ''))} chars"
        )
    try:
        resp = json.loads(resp_body or b"{}")
    except ValueError:
        lines.append(f"    response is not JSON: {resp_body[:120]!r}")
        return lines
    if isinstance(resp, dict) and "accepted_ids" in resp:
        acc = resp.get("accepted_ids", [])
        rej = resp.get("rejected", [])
        rc = resp.get("receipts", [])
        lines.append(f"    accepted {len(acc)}: {', '.join(short(i) for i in acc) or '-'}")
        for r in rej:
            lines.append(f"      X rejected {short(r.get('id'))}: {r.get('reason')}")
        lines.append(f"    receipts back {len(rc)}: " + (", ".join(f"{short(r.get('id'))}={r.get('st')}" for r in rc) or "-"))
    else:
        lines.append(f"    response: {json.dumps(resp, ensure_ascii=False)[:200]}")
    return lines


class Relay(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):  # we print our own lines
        pass

    def _relay(self):
        phone = self.client_address[0]
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length else b""
        url = args.target.rstrip("/") + self.path
        headers = {k: v for k, v in self.headers.items() if k.lower() not in ("host", "content-length", "connection")}
        started = time.perf_counter()
        try:
            req = urllib.request.Request(url, data=body or None, headers=headers, method=self.command)
            with urllib.request.urlopen(req, timeout=20) as r:
                status, resp_body, resp_headers = r.status, r.read(), r.headers
        except urllib.error.HTTPError as e:
            status, resp_body, resp_headers = e.code, e.read(), e.headers
        except Exception as e:  # backend down or unreachable
            status, resp_body, resp_headers = 502, json.dumps({"detail": f"monitor: backend unreachable ({e})"}).encode(), {}
        ms = (time.perf_counter() - started) * 1000

        self.send_response(status)
        ctype = resp_headers.get("Content-Type", "application/json") if resp_headers else "application/json"
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(resp_body)))
        self.end_headers()
        self.wfile.write(resp_body)

        with lock:
            if phone in silent:
                print(f"{now()}  {phone}  is back")
                silent.discard(phone)
            first = phone not in last_seen
            last_seen[phone] = time.time()
            if first:
                print(f"{now()}  {phone}  NEW PHONE connected")
            mark = "OK " if status < 400 else "ERR"
            path = self.path.split("?")[0]
            if path.endswith("/health") and not args.verbose_health and status < 400:
                pass  # health every 10 s per phone: shown only with --verbose-health
            else:
                print(f"{now()}  {phone}  {mark} {self.command} {path}  {status}  {ms:.0f} ms  {len(resp_body)} B")
            details = describe_sync(body, resp_body) if path.endswith("/mesh/sync") else []
            for line in details:
                print(line)
            if status >= 400 and not path.endswith("/mesh/sync"):
                print(f"    {resp_body[:200]!r}")
            log_file.write(json.dumps({
                "time": datetime.now().isoformat(timespec="seconds"), "phone": phone, "method": self.command,
                "path": path, "status": status, "ms": round(ms), "details": details,
            }, ensure_ascii=False) + "\n")
            log_file.flush()

    do_GET = do_POST = do_PATCH = do_PUT = do_DELETE = _relay


def watch_silence():
    while True:
        time.sleep(5)
        with lock:
            for phone, seen in last_seen.items():
                if phone not in silent and time.time() - seen > SILENT_AFTER_S:
                    silent.add(phone)
                    print(f"{now()}  {phone}  SILENT for {SILENT_AFTER_S}+ s (offline, app closed, or switched server)")


def announce(port: int):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    while True:
        targets = {"255.255.255.255"}
        try:
            for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
                ip = info[4][0]
                if not ip.startswith("127."):
                    targets.add(ip.rsplit(".", 1)[0] + ".255")
        except OSError:
            pass
        for t in targets:
            try:
                sock.sendto(f"NIDAA {port}".encode(), (t, DISCOVERY_PORT))
            except OSError:
                pass
        time.sleep(2)


def local_ips() -> list[str]:
    try:
        return sorted({i[4][0] for i in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET)
                       if not i[4][0].startswith("127.")})
    except OSError:
        return []


def main():
    global args, log_file
    try:  # Windows consoles default to a legacy code page
        import sys
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass
    p = argparse.ArgumentParser(description="Relay and log phone <-> platform traffic.")
    p.add_argument("--port", type=int, default=8080, help="port the phones connect to (default 8080)")
    p.add_argument("--target", default="http://127.0.0.1:8000", help="real backend (default http://127.0.0.1:8000)")
    p.add_argument("--announce", action="store_true", help="broadcast 'NIDAA <port>' so phones find the monitor")
    p.add_argument("--verbose-health", action="store_true", help="also print every /health check")
    p.add_argument("--log", default="sync_monitor.jsonl", help="JSON-lines log file")
    args = p.parse_args()

    log_file = open(args.log, "a", encoding="utf-8")
    server = ThreadingHTTPServer(("0.0.0.0", args.port), Relay)
    threading.Thread(target=watch_silence, daemon=True).start()
    if args.announce:
        threading.Thread(target=announce, args=(args.port,), daemon=True).start()

    print(f"Nidaa sync monitor: phones -> :{args.port} -> {args.target}")
    for ip in local_ips():
        print(f"  phone address to try: http://{ip}:{args.port}")
    print(f"  log: {args.log}   (Ctrl+C to stop)\n")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nstopped")


if __name__ == "__main__":
    main()
