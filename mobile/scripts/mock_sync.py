#!/usr/bin/env python3
"""Zero-dependency local mock server for testing Nidaa mobile GatewaySync over Wi-Fi."""

from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import socket
import sys


def detect_lan_ip() -> str:
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.connect(("8.8.8.8", 80))
            return s.getsockname()[0]
    except OSError:
        return "127.0.0.1"


class MockSyncHandler(BaseHTTPRequestHandler):
    def _send_json(self, status: int, payload: dict) -> None:
        raw = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self) -> None:
        if self.path.rstrip("/") in ("/api/v1/health", "/health"):
            self._send_json(200, {"status": "healthy", "database": "mock"})
            return
        self._send_json(404, {"detail": f"Not found: {self.path}"})

    def do_POST(self) -> None:
        length = int(self.headers.get("Content-Length", 0))
        raw_body = self.rfile.read(length).decode("utf-8") if length > 0 else "{}"
        try:
            body = json.loads(raw_body or "{}")
        except json.JSONDecodeError:
            self._send_json(400, {"detail": "Invalid JSON"})
            return

        envelopes = body.get("envelopes", [])
        since = body.get("since", 0)
        print(f"\n>>> POST {self.path} (envelopes={len(envelopes)}, since={since})")
        print(json.dumps(body, indent=2, ensure_ascii=False))

        accepted = [e["id"] for e in envelopes if isinstance(e, dict) and "id" in e]
        self._send_json(
            200,
            {
                "accepted_ids": accepted,
                "rejected": [],
                "receipts": [],
            },
        )


def main() -> None:
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8000
    lan_ip = detect_lan_ip()
    print(f"Nidaa mock sync server listening on 0.0.0.0:{port}")
    print(f"Use this URL in the mobile app: http://{lan_ip}:{port}")
    print(f"Browser health check:           http://{lan_ip}:{port}/api/v1/health")
    HTTPServer(("0.0.0.0", port), MockSyncHandler).serve_forever()


if __name__ == "__main__":
    main()
