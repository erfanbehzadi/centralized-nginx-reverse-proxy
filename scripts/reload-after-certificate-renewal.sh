#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
INVENTORY="${1:?Usage: sudo GATEWAY_CERT_DIR=/etc/nginx/ssl/centralized-gateway ./scripts/reload-after-certificate-renewal.sh inventory/production.private.json}"
CERT_FILE="/etc/letsencrypt/live/centralized-gateway/fullchain.pem"
if [[ -n "${GATEWAY_CERT_DIR:-}" ]]; then CERT_FILE="$GATEWAY_CERT_DIR/fullchain.pem"; fi

if [[ "$EUID" -ne 0 ]]; then
  echo "Run this hook as root." >&2
  exit 1
fi

# Invoke this script only after the certificate files have been atomically replaced.
python3 scripts/validate-certificate.py --inventory "$INVENTORY" --certificate "$CERT_FILE"
nginx -t
systemctl reload nginx
printf 'Nginx reloaded after certificate renewal.\n'
