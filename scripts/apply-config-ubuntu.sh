#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
INVENTORY="${1:?Usage: sudo ./scripts/apply-config-ubuntu.sh inventory/production.private.json}"
CERT_NAME="centralized-gateway"
[[ "$EUID" -eq 0 ]] || { echo "Run with sudo/root." >&2; exit 1; }
[[ -f "$INVENTORY" ]] || { echo "Inventory not found: $INVENTORY" >&2; exit 1; }
python3 scripts/validate-production-inventory.py "$INVENTORY"

CERT_ARGS=()
CERT_FILE="/etc/letsencrypt/live/$CERT_NAME/fullchain.pem"
if [[ -n "${GATEWAY_CERT_DIR:-}" ]]; then
  CERT_ARGS+=( --certificate-dir "$GATEWAY_CERT_DIR" )
  CERT_FILE="$GATEWAY_CERT_DIR/fullchain.pem"
fi
python3 scripts/validate-certificate.py --inventory "$INVENTORY" --certificate "$CERT_FILE"
python3 scripts/generate.py --inventory "$INVENTORY" --mode production --cert-name "$CERT_NAME" "${CERT_ARGS[@]}" --output build/production
BACKUP_DIR="/var/backups/centralized-gateway/$(date -u +%Y%m%dT%H%M%SZ)"
install -d -m 0750 "$BACKUP_DIR"
cp -a /etc/nginx/conf.d/gateway-*.conf "$BACKUP_DIR/" 2>/dev/null || true

restore() {
  find /etc/nginx/conf.d -maxdepth 1 -type f -name 'gateway-site-*.conf' -delete
  rm -f /etc/nginx/conf.d/gateway-global.conf /etc/nginx/conf.d/gateway-default.conf
  cp -a "$BACKUP_DIR"/gateway-*.conf /etc/nginx/conf.d/ 2>/dev/null || true
  nginx -t && systemctl reload nginx || true
}

rollback_on_error() {
  status=$?
  trap - ERR
  echo "Configuration update failed; restoring the previous gateway configuration." >&2
  restore
  exit "$status"
}
trap rollback_on_error ERR

install -m 0644 build/production/00-gateway-global.conf /etc/nginx/conf.d/gateway-global.conf
install -m 0644 build/production/01-gateway-default.conf /etc/nginx/conf.d/gateway-default.conf
find /etc/nginx/conf.d -maxdepth 1 -type f -name 'gateway-site-*.conf' -delete
for file in build/production/gateway-site-*.conf; do
  install -m 0644 "$file" "/etc/nginx/conf.d/$(basename "$file")"
done
nginx -t
systemctl reload nginx
trap - ERR
printf 'Nginx configuration updated. Backup: %s\n' "$BACKUP_DIR"
