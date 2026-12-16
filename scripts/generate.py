#!/usr/bin/env python3
"""Validate a JSON service inventory and generate Nginx virtual hosts."""

from __future__ import annotations

import argparse
import ipaddress
import json
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SLUG_RE = re.compile(r"^[a-z][a-z0-9-]{0,40}$")
HOST_RE = re.compile(r"^(?=.{1,253}$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)(?:\.(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?))*$")


def fail(message: str) -> None:
    raise ValueError(message)


def validate_host(value: object, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        fail(f"{field} must be a non-empty hostname or IP address")
    host = value.strip()
    try:
        ipaddress.ip_address(host)
        return host
    except ValueError:
        if not HOST_RE.fullmatch(host):
            fail(f"Invalid {field}: {host!r}")
        return host.lower()


def validate_domain(value: object, field: str) -> str:
    if not isinstance(value, str) or not HOST_RE.fullmatch(value.strip()):
        fail(f"{field} must be a DNS hostname (not an IP address)")
    domain = value.strip().lower()
    if "." not in domain:
        fail(f"{field} must be a fully qualified hostname")
    return domain


def load_inventory(path: Path) -> list[dict]:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"Inventory not found: {path}")
    except json.JSONDecodeError as exc:
        fail(f"Invalid JSON in {path}: {exc}")

    if not isinstance(data, dict) or not isinstance(data.get("services"), list):
        fail("Inventory must be a JSON object containing a 'services' array")

    services = []
    seen_ids, seen_domains = set(), set()
    for index, item in enumerate(data["services"], start=1):
        label = f"services[{index}]"
        if not isinstance(item, dict):
            fail(f"{label} must be an object")
        service_id = item.get("id")
        if not isinstance(service_id, str) or not SLUG_RE.fullmatch(service_id):
            fail(f"{label}.id must match {SLUG_RE.pattern}")
        if service_id in seen_ids:
            fail(f"Duplicate service id: {service_id}")
        seen_ids.add(service_id)

        domain = validate_domain(item.get("domain"), f"{label}.domain")
        if domain in seen_domains:
            fail(f"Duplicate domain: {domain}")
        seen_domains.add(domain)

        upstream = item.get("upstream")
        if not isinstance(upstream, dict):
            fail(f"{label}.upstream must be an object")
        upstream_host = validate_host(upstream.get("host"), f"{label}.upstream.host")
        port = upstream.get("port")
        if isinstance(port, bool) or not isinstance(port, int) or not 1 <= port <= 65535:
            fail(f"{label}.upstream.port must be an integer from 1 to 65535")

        services.append({
            "id": service_id,
            "domain": domain,
            "upstream_host": upstream_host,
            "upstream_port": port,
            "description": str(item.get("description", ""))[:160],
        })

    if not services:
        fail("Inventory contains no services")
    return services


def render_http_server(service: dict, mode: str) -> str:
    domain = service["domain"]
    if mode == "bootstrap":
        return f"""# Generated file. Edit the JSON inventory, not this file.
server {{
    listen 80;
    server_name {domain};

    location ^~ /.well-known/acme-challenge/ {{
        root /var/www/certbot;
        default_type text/plain;
        try_files $uri =404;
    }}

    location / {{
        return 503 "TLS certificate provisioning in progress\\n";
    }}
}}
"""
    return f"""# Generated file. Edit the JSON inventory, not this file.
server {{
    listen 80;
    server_name {domain};

    location ^~ /.well-known/acme-challenge/ {{
        root /var/www/certbot;
        default_type text/plain;
        try_files $uri =404;
    }}

    location / {{
        return 301 https://$host$request_uri;
    }}
}}
"""


def render_https_server(service: dict, mode: str, cert_name: str, certificate_dir: str | None) -> str:
    domain = service["domain"]
    upstream_host = service["upstream_host"]
    try:
        parsed_upstream = ipaddress.ip_address(upstream_host)
        if parsed_upstream.version == 6:
            upstream_host = f"[{upstream_host}]"
    except ValueError:
        pass
    upstream = f"{upstream_host}:{service['upstream_port']}"
    if mode == "lab":
        cert = "/etc/nginx/certs/lab.crt"
        key = "/etc/nginx/certs/lab.key"
        access_log = "/dev/stdout"
        error_log = "/dev/stderr warn"
    else:
        cert_dir = certificate_dir.rstrip("/") if certificate_dir else f"/etc/letsencrypt/live/{cert_name}"
        cert = f"{cert_dir}/fullchain.pem"
        key = f"{cert_dir}/privkey.pem"
        access_log = "/var/log/nginx/centralized-gateway-access.log"
        error_log = "/var/log/nginx/centralized-gateway-error.log warn"

    return f"""server {{
    listen 443 ssl;
    server_name {domain};

    ssl_certificate     {cert};
    ssl_certificate_key {key};
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_session_cache shared:GatewayTLS:10m;
    ssl_session_timeout 10m;
    ssl_session_tickets off;

    access_log {access_log} gateway_json;
    error_log  {error_log};

    add_header Strict-Transport-Security "max-age=15552000" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
    add_header X-Frame-Options "SAMEORIGIN" always;

    location = /__gateway/health {{
        default_type application/json;
        return 200 '{{"status":"ok","gateway":"nginx","service":"{service['id']}"}}';
    }}

    location / {{
        limit_req zone=gateway_per_ip burst=40 nodelay;
        limit_req_status 429;

        proxy_pass http://{upstream};
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_set_header X-Forwarded-Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Request-ID $request_id;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;

        proxy_connect_timeout 5s;
        proxy_send_timeout 60s;
        proxy_read_timeout 60s;
        proxy_buffering on;
    }}
}}
"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--inventory", type=Path, required=True)
    parser.add_argument("--mode", choices=("lab", "bootstrap", "production"), required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--cert-name", default="centralized-gateway")
    parser.add_argument("--certificate-dir", help="Use an existing certificate directory containing fullchain.pem and privkey.pem")
    parser.add_argument("--validate-only", action="store_true")
    args = parser.parse_args()

    try:
        services = load_inventory(args.inventory)
        if not SLUG_RE.fullmatch(args.cert_name):
            fail("--cert-name must be a lowercase slug (letters, digits and hyphens)")
        if args.validate_only:
            print(f"Inventory valid: {len(services)} services")
            return 0

        out = args.output.resolve()
        out.mkdir(parents=True, exist_ok=True)
        for old in out.glob("gateway-site-*.conf"):
            old.unlink()
        for old in (out / "00-gateway-global.conf", out / "01-gateway-default.conf"):
            if old.exists():
                old.unlink()

        shutil.copy2(ROOT / "nginx/templates/00-gateway-global.conf", out / "00-gateway-global.conf")
        shutil.copy2(ROOT / "nginx/templates/01-gateway-default.conf", out / "01-gateway-default.conf")

        # Provide a deterministic TLS catch-all without depending on newer
        # ssl_reject_handshake support (Ubuntu LTS may ship older Nginx builds).
        if args.mode == "lab":
            default_cert = "/etc/nginx/certs/lab.crt"
            default_key = "/etc/nginx/certs/lab.key"
            default_error_log = "/dev/stderr warn"
        elif args.mode == "production":
            cert_dir = args.certificate_dir.rstrip("/") if args.certificate_dir else f"/etc/letsencrypt/live/{args.cert_name}"
            default_cert = f"{cert_dir}/fullchain.pem"
            default_key = f"{cert_dir}/privkey.pem"
            default_error_log = "/var/log/nginx/centralized-gateway-error.log warn"
        else:
            default_cert = default_key = default_error_log = None

        if default_cert and default_key:
            with (out / "01-gateway-default.conf").open("a", encoding="utf-8") as default_file:
                default_file.write(f"\nserver {{\n    listen 443 ssl default_server;\n    server_name _;\n    ssl_certificate {default_cert};\n    ssl_certificate_key {default_key};\n    ssl_protocols TLSv1.2 TLSv1.3;\n    access_log off;\n    error_log {default_error_log};\n    return 444;\n}}\n")

        for service in services:
            content = render_http_server(service, args.mode)
            if args.mode != "bootstrap":
                content += "\n" + render_https_server(service, args.mode, args.cert_name, args.certificate_dir)
            (out / f"gateway-site-{service['id']}.conf").write_text(content, encoding="utf-8")

        print(f"Generated {len(services)} Nginx site configurations in {out}")
        return 0
    except (ValueError, OSError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
