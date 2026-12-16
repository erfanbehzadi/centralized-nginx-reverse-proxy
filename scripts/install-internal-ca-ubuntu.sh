#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
INVENTORY="${1:?Usage: sudo GATEWAY_CERT_DIR=/etc/nginx/ssl/centralized-gateway ./scripts/install-internal-ca-ubuntu.sh inventory/production.private.json}"
CERT_DIR="${GATEWAY_CERT_DIR:-/etc/nginx/ssl/centralized-gateway}"
[[ "$EUID" -eq 0 ]] || { echo "Run with sudo/root." >&2; exit 1; }
[[ -f "$INVENTORY" ]] || { echo "Inventory not found: $INVENTORY" >&2; exit 1; }
python3 scripts/validate-production-inventory.py "$INVENTORY"
[[ -s "$CERT_DIR/fullchain.pem" && -s "$CERT_DIR/privkey.pem" ]] || {
  echo "Expected fullchain.pem and privkey.pem in $CERT_DIR" >&2; exit 1;
}
python3 scripts/validate-certificate.py --inventory "$INVENTORY" --certificate "$CERT_DIR/fullchain.pem"

python3 scripts/generate.py --inventory "$INVENTORY" --mode production --certificate-dir "$CERT_DIR" --output build/production
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y nginx python3
install -d -m 0755 /var/backups/centralized-gateway
BACKUP_DIR="/var/backups/centralized-gateway/$(date -u +%Y%m%dT%H%M%SZ)"
install -d -m 0750 "$BACKUP_DIR"
cp -a /etc/nginx/conf.d/gateway-*.conf "$BACKUP_DIR/" 2>/dev/null || true

rollback_initial_install() {
  status=$?
  trap - ERR
  echo "Installation failed; restoring the previous Nginx gateway configuration." >&2
  find /etc/nginx/conf.d -maxdepth 1 -type f -name 'gateway-site-*.conf' -delete
  rm -f /etc/nginx/conf.d/gateway-global.conf /etc/nginx/conf.d/gateway-default.conf
  cp -a "$BACKUP_DIR"/gateway-*.conf /etc/nginx/conf.d/ 2>/dev/null || true
  if [[ -L "$BACKUP_DIR/sites-enabled-default" && ! -e /etc/nginx/sites-enabled/default && ! -L /etc/nginx/sites-enabled/default ]]; then
    mv "$BACKUP_DIR/sites-enabled-default" /etc/nginx/sites-enabled/default
  fi
  nginx -t && systemctl reload nginx || true
  exit "$status"
}
trap rollback_initial_install ERR

if [[ -L /etc/nginx/sites-enabled/default ]]; then
  mv /etc/nginx/sites-enabled/default "$BACKUP_DIR/sites-enabled-default"
elif [[ -e /etc/nginx/sites-enabled/default ]]; then
  echo "A non-symlink /etc/nginx/sites-enabled/default exists. Review it manually before installation." >&2
  exit 1
fi
install -m 0644 build/production/00-gateway-global.conf /etc/nginx/conf.d/gateway-global.conf
install -m 0644 build/production/01-gateway-default.conf /etc/nginx/conf.d/gateway-default.conf
find /etc/nginx/conf.d -maxdepth 1 -type f -name 'gateway-site-*.conf' -delete
for file in build/production/gateway-site-*.conf; do
  install -m 0644 "$file" "/etc/nginx/conf.d/$(basename "$file")"
done
nginx -t
systemctl enable --now nginx
systemctl reload nginx
trap - ERR
printf 'Internal-CA gateway configuration installed. Certificate directory: %s\n' "$CERT_DIR"
printf 'Certificate renewal is managed by your internal PKI. Reload Nginx after certificate replacement.\n'
