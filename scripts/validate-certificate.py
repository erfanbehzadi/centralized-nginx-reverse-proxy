#!/usr/bin/env python3
"""Check that a PEM certificate contains SANs for every service hostname."""
import argparse
import json
import ssl
import sys
from pathlib import Path


def san_matches(hostname: str, pattern: str) -> bool:
    hostname = hostname.lower().rstrip(".")
    pattern = pattern.lower().rstrip(".")
    if pattern.startswith("*."):
        suffix = pattern[1:]
        return hostname.endswith(suffix) and hostname.count(".") == pattern.count(".")
    return hostname == pattern


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--inventory", type=Path, required=True)
    parser.add_argument("--certificate", type=Path, required=True)
    args = parser.parse_args()

    try:
        services = json.loads(args.inventory.read_text(encoding="utf-8"))["services"]
        cert_info = ssl._ssl._test_decode_cert(str(args.certificate))
    except (OSError, KeyError, TypeError, json.JSONDecodeError, ValueError) as exc:
        print(f"ERROR: unable to inspect inventory or certificate: {exc}", file=sys.stderr)
        return 2

    sans = [value for kind, value in cert_info.get("subjectAltName", []) if kind == "DNS"]
    if not sans:
        print("ERROR: certificate has no DNS Subject Alternative Names (SANs).", file=sys.stderr)
        return 2

    missing = [service.get("domain", "<missing-domain>") for service in services
               if not any(san_matches(service.get("domain", ""), san) for san in sans)]
    if missing:
        print("ERROR: certificate does not cover these service hostnames:", file=sys.stderr)
        for hostname in missing:
            print(f"  - {hostname}", file=sys.stderr)
        return 1

    print(f"Certificate SAN check passed: {len(services)} service hostnames covered.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
