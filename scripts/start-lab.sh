#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

command -v docker >/dev/null 2>&1 || { echo "Docker is required." >&2; exit 1; }
docker compose version >/dev/null 2>&1 || { echo "Docker Compose v2 is required." >&2; exit 1; }

mkdir -p lab/certs
if [[ ! -s lab/certs/lab.crt || ! -s lab/certs/lab.key ]]; then
  command -v openssl >/dev/null 2>&1 || { echo "OpenSSL is required to create the local lab certificate." >&2; exit 1; }
  openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
    -keyout lab/certs/lab.key -out lab/certs/lab.crt \
    -config lab/certs/openssl.cnf -extensions v3_req \
    -subj "/CN=service01.lab.test"
  chmod 600 lab/certs/lab.key
fi

python3 scripts/generate.py --inventory inventory/lab.json --mode lab --output build/lab
docker compose -f lab/docker-compose.yml up --build -d
printf '\nLab started. HTTPS is exposed on https://<service-name>.lab.test:8443\n'
printf 'Run: bash ./scripts/test-lab.sh\n'
