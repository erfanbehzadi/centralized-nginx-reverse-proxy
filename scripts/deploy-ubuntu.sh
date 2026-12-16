#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
INVENTORY="${1:-inventory/production.example.json}"
CERT_NAME="centralized-gateway"
EMAIL="${GATEWAY_CONTACT_EMAIL:-}"

if [[ "$EUID" -ne 0 ]]; then
  echo "Run this script with sudo/root." >&2
  exit 1
fi
if [[ -z "$EMAIL" ]]; then
  echo "Set GATEWAY_CONTACT_EMAIL to an email address used for ACME registration." >&2
  exit 1
fi
if [[ ! -f "$INVENTORY" ]]; then
  echo "Inventory not found: $INVENTORY" >&2
  exit 1
fi
python3 scripts/validate-production-inventory.py "$INVENTORY"

# Prevent accidental issuance attempts against documentation-only sample names.
python3 - "$INVENTORY" <<'PYCODE'
import json, sys
services = json.loads(open(sys.argv[1], encoding='utf-8').read())['services']
placeholder_suffixes = ('.example.com', '.example', '.invalid', '.localhost', '.local', '.test')
placeholder = [s['domain'] for s in services if s['domain'].endswith(placeholder_suffixes)]
if placeholder:
    raise SystemExit('Replace documentation hostnames before deployment: ' + ', '.join(placeholder))
print(f"Validated {len(services)} service hostnames.")
PYCODE

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y nginx certbot python3
install -d -m 0755 /var/www/certbot
install -d -m 0755 /var/backups/centralized-gateway
BACKUP_DIR="/var/backups/centralized-gateway/$(date -u +%Y%m%dT%H%M%SZ)"
install -d -m 0750 "$BACKUP_DIR"
cp -a /etc/nginx/conf.d/gateway-*.conf "$BACKUP_DIR/" 2>/dev/null || true

rollback_initial_install() {
  status=$?
  trap - ERR
  echo "Deployment failed; restoring the previous Nginx gateway configuration." >&2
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

# This installer is intended for a dedicated gateway VM. Disable only the
# stock Nginx default-site symlink; refuse to move a regular custom file.
if [[ -L /etc/nginx/sites-enabled/default ]]; then
  mv /etc/nginx/sites-enabled/default "$BACKUP_DIR/sites-enabled-default"
elif [[ -e /etc/nginx/sites-enabled/default ]]; then
  echo "A non-symlink /etc/nginx/sites-enabled/default exists. Review it manually before deployment." >&2
  exit 1
fi

# Stage HTTP-only virtual hosts so the ACME HTTP-01 challenge can be served.
python3 scripts/generate.py --inventory "$INVENTORY" --mode bootstrap --output build/bootstrap
install -m 0644 nginx/templates/00-gateway-global.conf /etc/nginx/conf.d/gateway-global.conf
install -m 0644 build/bootstrap/01-gateway-default.conf /etc/nginx/conf.d/gateway-default.conf
find /etc/nginx/conf.d -maxdepth 1 -type f -name 'gateway-site-*.conf' -delete
for file in build/bootstrap/gateway-site-*.conf; do
  install -m 0644 "$file" "/etc/nginx/conf.d/$(basename "$file")"
done
nginx -t
systemctl enable --now nginx
systemctl reload nginx

# A single SAN certificate covers all managed service hostnames.
mapfile -t DOMAINS < <(python3 - "$INVENTORY" <<'PYCODE'
import json, sys
for service in json.load(open(sys.argv[1], encoding='utf-8'))['services']:
    print(service['domain'])
PYCODE
)
DOMAIN_ARGS=()
for domain in "${DOMAINS[@]}"; do DOMAIN_ARGS+=( -d "$domain" ); done
certbot certonly --non-interactive --agree-tos --email "$EMAIL" \
  --webroot --webroot-path /var/www/certbot \
  --cert-name "$CERT_NAME" --expand "${DOMAIN_ARGS[@]}"
python3 scripts/validate-certificate.py --inventory "$INVENTORY" --certificate "/etc/letsencrypt/live/$CERT_NAME/fullchain.pem"

# Install final HTTPS virtual hosts after the certificate exists.
python3 scripts/generate.py --inventory "$INVENTORY" --mode production --cert-name "$CERT_NAME" --output build/production
install -m 0644 build/production/00-gateway-global.conf /etc/nginx/conf.d/gateway-global.conf
install -m 0644 build/production/01-gateway-default.conf /etc/nginx/conf.d/gateway-default.conf
find /etc/nginx/conf.d -maxdepth 1 -type f -name 'gateway-site-*.conf' -delete
for file in build/production/gateway-site-*.conf; do
  install -m 0644 "$file" "/etc/nginx/conf.d/$(basename "$file")"
done
nginx -t
systemctl reload nginx

# Reload Nginx only after Certbot has successfully renewed a certificate.
install -d -m 0755 /etc/letsencrypt/renewal-hooks/deploy
cat > /etc/letsencrypt/renewal-hooks/deploy/50-reload-centralized-gateway <<'HOOK'
#!/bin/sh
set -eu
nginx -t
systemctl reload nginx
HOOK
chmod 0755 /etc/letsencrypt/renewal-hooks/deploy/50-reload-centralized-gateway
systemctl enable --now certbot.timer 2>/dev/null || true
trap - ERR

printf '\nDeployment completed. Managed hostnames: %s\n' "${#DOMAINS[@]}"
printf 'Certificate name: %s\n' "$CERT_NAME"
printf 'Nginx config test: passed\n'
printf 'Review DNS, firewall, and backend reachability before opening access.\n'
