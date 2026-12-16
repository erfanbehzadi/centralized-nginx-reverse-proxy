#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

command -v curl >/dev/null 2>&1 || { echo "curl is required." >&2; exit 1; }
python3 - <<'PY'
import json, subprocess, sys
from pathlib import Path
inventory = json.loads(Path('inventory/lab.json').read_text())
failed = []
for service in inventory['services']:
    domain = service['domain']
    expected = service['upstream']['host']
    url = f'https://{domain}:8443/health'
    result = subprocess.run(
        ['curl', '--silent', '--show-error', '--insecure', '--fail',
         '--resolve', f'{domain}:8443:127.0.0.1', url],
        text=True, capture_output=True
    )
    if result.returncode:
        failed.append((domain, result.stderr.strip() or f'curl exit {result.returncode}'))
        print(f'FAIL  {domain}: {failed[-1][1]}')
        continue
    try:
        payload = json.loads(result.stdout)
    except json.JSONDecodeError:
        failed.append((domain, 'Backend response was not valid JSON'))
        print(f'FAIL  {domain}: invalid JSON')
        continue
    if payload.get('service') != expected or payload.get('status') != 'ok':
        failed.append((domain, f'unexpected backend response: {payload}'))
        print(f'FAIL  {domain}: unexpected backend')
    else:
        print(f'PASS  {domain} -> {payload["service"]}')

if failed:
    print(f'
{len(failed)} of {len(inventory["services"])} checks failed.', file=sys.stderr)
    sys.exit(1)
print(f'
All {len(inventory["services"])} routes passed.')
PY
