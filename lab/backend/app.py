"""Tiny standard-library backend used only by the local demonstration lab."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import socket

SERVICE_NAME = os.environ.get("SERVICE_NAME", "unnamed-backend")


class Handler(BaseHTTPRequestHandler):
    server_version = "GatewayLabBackend"

    def do_GET(self):
        payload = {
            "status": "ok",
            "service": SERVICE_NAME,
            "container": socket.gethostname(),
            "path": self.path,
            "received_host": self.headers.get("Host", ""),
            "forwarded_for": self.headers.get("X-Forwarded-For", ""),
            "forwarded_proto": self.headers.get("X-Forwarded-Proto", ""),
        }
        body = json.dumps(payload, indent=2).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        # Keep lab output predictable and avoid noisy default access logs.
        print(f"{SERVICE_NAME} - {self.address_string()} - {fmt % args}", flush=True)


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
