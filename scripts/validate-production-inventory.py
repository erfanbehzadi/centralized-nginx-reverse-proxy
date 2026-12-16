#!/usr/bin/env python3
"""Reject documentation-only hostnames and addresses in a deploy inventory."""
import ipaddress
import json
import sys
from pathlib import Path

if len(sys.argv) != 2:
    raise SystemExit("Usage: validate-production-inventory.py INVENTORY.json")
path = Path(sys.argv[1])
try:
    services = json.loads(path.read_text(encoding="utf-8"))["services"]
except (OSError, KeyError, TypeError, json.JSONDecodeError) as exc:
    raise SystemExit(f"Unable to read service inventory: {exc}")

reserved_suffixes = (".example.com", ".example", ".invalid", ".localhost", ".test")
reserved_networks = (ipaddress.ip_network("192.0.2.0/24"), ipaddress.ip_network("198.51.100.0/24"), ipaddress.ip_network("203.0.113.0/24"))
problems = []
for service in services:
    if not isinstance(service, dict):
        continue
    domain_value = service.get("domain", "")
    host = service.get("upstream", {}).get("host", "") if isinstance(service.get("upstream"), dict) else ""
    domain = domain_value.lower() if isinstance(domain_value, str) else ""
    if domain.endswith(reserved_suffixes):
        problems.append(f"{domain} is a documentation-only hostname")
    if not isinstance(host, str):
        continue
    try:
        address = ipaddress.ip_address(host)
    except ValueError:
        continue
    if any(address in network for network in reserved_networks):
        problems.append(f"{host} is a documentation-only address")

if problems:
    raise SystemExit("Refusing deployment with example inventory values:\n- " + "\n- ".join(problems))
print(f"Production inventory check passed: {len(services)} services")
