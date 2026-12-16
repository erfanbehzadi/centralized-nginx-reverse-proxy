#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

command -v curl >/dev/null 2>&1 || { echo "curl is required." >&2; exit 1; }

python3 - <<'PY'
import json
import subprocess
import sys
from pathlib import Path

inventory = json.loads(Path("inventory/lab.json").read_text(encoding="utf-8"))
failed = []

for service in inventory["services"]:
    domain = service["domain"]
    expected = service["upstream"]["host"]
    url = f"https://{domain}:8443/health"

    result = subprocess.run(
        [
            "curl",
            "--silent",
            "--show-error",
            "--insecure",
            "--fail",
            "--resolve",
            f"{domain}:8443:127.0.0.1",
            url,
        ],
        text=True,
        capture_output=True,
    )

    if result.returncode:
        reason = result.stderr.strip() or f"curl exit {result.returncode}"
        failed.append((domain, reason))
        print(f"FAIL  {domain}: {reason}")
        continue

    try:
        payload = json.loads(result.stdout)
    except json.JSONDecodeError:
        failed.append((domain, "Backend response was not valid JSON"))
        print(f"FAIL  {domain}: invalid JSON")
        continue

    if payload.get("service") != expected or payload.get("status") != "ok":
        reason = f"unexpected backend response: {payload}"
        failed.append((domain, reason))
        print(f"FAIL  {domain}: {reason}")
    else:
        print(f"PASS  {domain} -> {payload['service']}")

if failed:
    print()
    print(
        f"{len(failed)} of {len(inventory['services'])} checks failed.",
        file=sys.stderr,
    )
    sys.exit(1)

print()
print(f"All {len(inventory['services'])} routes passed.")
PY
