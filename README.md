<div align="center">

# Centralized Nginx Reverse Proxy

**A single gateway for multiple internal services — centralized TLS, hostname-based routing, and controlled configuration rollout.**

![Nginx](https://img.shields.io/badge/Nginx-reverse%20proxy-009639?logo=nginx&logoColor=white)
![Docker Compose](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![Python](https://img.shields.io/badge/Python-configuration%20generator-3776AB?logo=python&logoColor=white)
![Services](https://img.shields.io/badge/demo%20routes-20-0f766e)
![GitHub Actions](https://github.com/erfanbehzadi/centralized-nginx-reverse-proxy/actions/workflows/validate.yml/badge.svg?branch=main)
![License](https://img.shields.io/badge/license-MIT-blue)

**Quick navigation:** [Architecture](#architecture) · [Run the lab](#run-the-20-service-lab) · [Production deployment](#production-deployment-on-ubuntu) · [Add a service](#add-a-service) · [Tests](#development-and-tests)

</div>

---

## Overview

This repository demonstrates a centralized reverse-proxy design for environments where many application services run on separate internal servers.

Instead of maintaining TLS certificates and service-facing web-server configuration independently on every application host, service DNS names point to one gateway VM. Nginx terminates HTTPS centrally and forwards each request to the configured backend using the requested hostname.

The project includes a **20-service local lab**, a validated JSON inventory, a configuration generator, an Ubuntu deployment workflow, and automated GitHub Actions validation. All included domains and upstream addresses are examples reserved for documentation or local testing.

> **Scope:** This project centralizes the gateway layer (DNS target, TLS termination, virtual hosts, proxy routing, and gateway logs). It does not remotely administer operating systems or application settings on backend servers, and it does not replace infrastructure monitoring such as Zabbix or Prometheus.

## Why centralize the gateway?

With dozens of independent services, distributing certificate installation, renewal, and web-server changes across every application server creates repetitive operational work and increases the risk of inconsistent configuration.

A centralized gateway provides:

- One managed location for TLS certificates and renewal.
- One Nginx configuration layer for service hostnames and backend destinations.
- A consistent place for access logging, request limits, security headers, and proxy timeouts.
- A controlled change process: update inventory, generate configuration, validate with `nginx -t`, then reload Nginx.
- Backend isolation: application ports do not need to be exposed directly to end users.

## Architecture

![Centralized gateway architecture](docs/images/architecture.svg)

### Request flow

![Request flow](docs/images/request-flow.svg)

1. A client requests `https://app01.example.com`.
2. The corresponding DNS record resolves to the central gateway address.
3. Nginx accepts HTTPS and selects a virtual host using the requested hostname (SNI/Host).
4. Nginx forwards the request to the configured backend IP and port.
5. The backend response returns through the same gateway.

### TLS lifecycle

![TLS lifecycle](docs/images/tls-lifecycle.svg)

The gateway uses one SAN certificate covering every managed service hostname. For private services reachable only over a corporate LAN or VPN, the recommended model is an organization-managed internal CA: the internal PKI issues and renews the certificate, while the gateway validates SAN coverage, checks the Nginx configuration, and reloads Nginx after renewal. A separate optional Certbot workflow is included for publicly validated domains.

**Important certificate constraint:** Public ACME certificate authorities cannot issue publicly trusted certificates for private-only suffixes such as `.local` or `.test`. For internal-only services, use your organization's internal CA and distribute its trusted root certificate to managed client devices.

The included Certbot deployment script implements HTTP-01 validation and therefore requires real public hostnames to resolve to the gateway and inbound TCP/80 to be reachable by the ACME validation service.

## Repository contents

```text
.
├── .github/
│   └── workflows/
│       └── validate.yml              # GitHub Actions validation workflow
├── docs/
│   └── images/                       # Local SVG diagrams used by README
├── inventory/
│   ├── lab.json                      # 20 Docker-network demo services
│   └── production.example.json       # 20 sanitized example backends
├── lab/
│   ├── backend/                      # Tiny standard-library demo HTTP app
│   ├── certs/                        # Local SAN certificate configuration
│   └── docker-compose.yml            # Gateway + 20 backends
├── nginx/
│   ├── nginx.conf                    # Lab Nginx main configuration
│   └── templates/                    # Shared HTTP defaults and fallback hosts
├── scripts/
│   ├── generate.py                   # Inventory validation + vhost generation
│   ├── start-lab.*                   # Start the local lab
│   ├── test-lab.*                    # Test all 20 host-based routes
│   ├── stop-lab.*                    # Stop the local lab
│   ├── validate-production-inventory.py
│   ├── validate-certificate.py       # Ensure all services are covered by TLS SANs
│   ├── deploy-ubuntu.sh              # Initial Ubuntu deployment + ACME HTTP-01
│   ├── install-internal-ca-ubuntu.sh # Initial install using an internal CA
│   ├── apply-config-ubuntu.sh        # Safe configuration update + rollback
│   └── reload-after-certificate-renewal.sh
└── tests/
    └── test_generator.py             # Inventory validation tests
```

## Run the 20-service lab

### Requirements

- Docker Desktop (Windows/macOS) or Docker Engine (Linux).
- Docker Compose v2.
- Python 3.10+.
- On Linux/macOS, OpenSSL for local certificate generation. On Windows, the PowerShell launcher runs OpenSSL in a temporary Alpine container.

### Windows (PowerShell)

Open this repository folder in VS Code, then open a PowerShell terminal:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\scripts\start-lab.ps1
```

Check every route:

```powershell
.\scripts\test-lab.ps1
```

Stop the lab:

```powershell
.\scripts\stop-lab.ps1
```

### Linux / macOS

```bash
bash ./scripts/start-lab.sh
bash ./scripts/test-lab.sh
bash ./scripts/stop-lab.sh
```

The launch script generates the Nginx configuration from `inventory/lab.json`, creates a local self-signed certificate, and starts the gateway plus 20 isolated demo backends.

### Open the demo services

The lab maps host port `8443` to Nginx port `443`. The test scripts use `curl --resolve`, so editing the operating system's hosts file is not required.

For browser access, add the following line to your local hosts file:

```text
127.0.0.1 service01.lab.test service02.lab.test service03.lab.test service04.lab.test service05.lab.test service06.lab.test service07.lab.test service08.lab.test service09.lab.test service10.lab.test service11.lab.test service12.lab.test service13.lab.test service14.lab.test service15.lab.test service16.lab.test service17.lab.test service18.lab.test service19.lab.test service20.lab.test
```

Then open `https://service01.lab.test:8443/health` through `https://service20.lab.test:8443/health`.

The browser will warn about the certificate because the lab uses a self-signed certificate. This is expected for local testing only. Do not use this certificate in a real environment.

### Useful commands

```bash
# Current containers
docker compose -f lab/docker-compose.yml ps

# Gateway logs
docker compose -f lab/docker-compose.yml logs -f gateway

# Validate generated Nginx configuration
docker compose -f lab/docker-compose.yml exec gateway nginx -t

# Show one backend response
curl -k --resolve service01.lab.test:8443:127.0.0.1 https://service01.lab.test:8443/health
```

## Production deployment on Ubuntu

The production deployment script is intentionally separate from the local lab. It changes Nginx configuration on the target VM and requests a certificate. It is designed for a dedicated gateway VM: it moves Ubuntu's stock `sites-enabled/default` symlink into the timestamped backup directory so the gateway's default virtual hosts can own ports 80 and 443. It refuses to move a regular custom file. Do not run it against an existing shared Nginx host until its configuration has been reviewed.

### 1. Prepare a private inventory

Copy the sanitized example file on the gateway VM:

```bash
cp inventory/production.example.json inventory/production.private.json
```

Edit `inventory/production.private.json` with your own service FQDNs and backend IP addresses. The private file is excluded by `.gitignore` and must never be committed.

Example entry:

```json
{
  "id": "portal",
  "domain": "portal.your-owned-domain.example",
  "upstream": {
    "host": "192.0.2.50",
    "port": 8080
  },
  "description": "Internal portal"
}
```

Use a real domain that your organization controls. The address above is from the RFC 5737 documentation-only range; it is not a real backend. Replace both the hostname and backend address in your private inventory.

### 2. Configure DNS

Create an A record for every service hostname, all pointing to the central gateway's IP address. Do **not** point those records directly to each backend.

```text
portal.your-owned-domain.example  A  <CENTRAL_GATEWAY_IP>
api.your-owned-domain.example     A  <CENTRAL_GATEWAY_IP>
```

Create AAAA records only when the gateway is correctly configured and reachable over IPv6.

For an internal gateway, these records belong in the organization's private DNS zone and should resolve to the gateway's private IP. Users must access the services from the corporate LAN or VPN. Do not publish private backend addresses in public DNS.

### 3. Review network access

- Allow client traffic to the gateway on TCP/443.
- Allow TCP/80 if using the included ACME HTTP-01 workflow.
- On each backend, allow the application port only from the gateway's private address.
- Do not expose backend application ports directly to untrusted networks.
- Keep SSH management separate from the application gateway.

### 4. Install the gateway certificate and configuration

#### Internal-only services (recommended for private DNS)

For services reachable only from the corporate LAN or VPN, use the organization's internal PKI. Request **one TLS certificate with every service hostname in its Subject Alternative Name (SAN) list**. The private key remains on the gateway VM and must never enter this repository.

Place the certificate and key on the gateway VM:

```text
/etc/nginx/ssl/centralized-gateway/fullchain.pem
/etc/nginx/ssl/centralized-gateway/privkey.pem
```

Set restrictive ownership and permissions:

```bash
sudo chown -R root:root /etc/nginx/ssl/centralized-gateway
sudo chmod 750 /etc/nginx/ssl/centralized-gateway
sudo chmod 600 /etc/nginx/ssl/centralized-gateway/privkey.pem
```

Install the generated gateway configuration:

```bash
sudo GATEWAY_CERT_DIR=/etc/nginx/ssl/centralized-gateway \
  bash ./scripts/install-internal-ca-ubuntu.sh inventory/production.private.json
```

The installer checks the inventory, backs up existing gateway files, validates the configuration with `nginx -t`, and reloads Nginx only after validation succeeds. It is intended for a **dedicated gateway VM** and moves Ubuntu's stock `sites-enabled/default` symlink into its backup directory. It refuses to move a regular custom file.

Install the organization's internal root CA on client devices through the approved endpoint-management process. Without a trusted root CA, browsers will still show a certificate warning even when the certificate SANs are correct.

Certificate renewal remains the responsibility of the internal PKI. Configure its post-renewal hook to run this script after atomically replacing `fullchain.pem` and `privkey.pem`:

```bash
sudo GATEWAY_CERT_DIR=/etc/nginx/ssl/centralized-gateway \
  bash ./scripts/reload-after-certificate-renewal.sh inventory/production.private.json
```

The hook first verifies that the renewed certificate still covers every service hostname, then runs `nginx -t` and reloads Nginx only when both checks succeed.

#### Publicly validated domains (optional Certbot workflow)

Use the included Certbot installer only when every hostname is a real domain controlled by your organization and the ACME validation service can reach the gateway on TCP/80. The script uses HTTP-01; it will **not** work for names reachable only through private DNS or a VPN.

```bash
export GATEWAY_CONTACT_EMAIL="ops-contact@your-owned-domain.example"
sudo --preserve-env=GATEWAY_CONTACT_EMAIL \
  bash ./scripts/deploy-ubuntu.sh inventory/production.private.json
```

The installer requests one SAN certificate covering all inventory hostnames, installs the HTTPS virtual hosts, and creates a Certbot deploy hook that runs `nginx -t` and reloads Nginx after a successful renewal. Certbot retains the hostname set from the issued certificate configuration. For a public domain with private DNS records, a supported DNS-01 Certbot plugin may be used instead, but that workflow must be configured separately.

### 5. Update the service list later

Edit `inventory/production.private.json` on the gateway VM. Add, change, or remove service entries, then apply the generated configuration.

For an internal-CA certificate:

```bash
sudo GATEWAY_CERT_DIR=/etc/nginx/ssl/centralized-gateway \
  bash ./scripts/apply-config-ubuntu.sh inventory/production.private.json
```

For a Certbot-managed certificate:

```bash
sudo bash ./scripts/apply-config-ubuntu.sh inventory/production.private.json
```

The update script rejects documentation-only example values, verifies that the active certificate covers every hostname, backs up the previous gateway-managed files, runs `nginx -t`, restores the previous files if validation fails, and reloads Nginx only after validation succeeds. When adding a new hostname, renew or reissue the SAN certificate with the full updated hostname list before applying the inventory.

## Add a service

![Service onboarding](docs/images/add-service.svg)

Add one entry to the inventory. The generator creates a dedicated virtual-host file; do not edit generated files by hand.

```json
{
  "id": "reports",
  "domain": "reports.your-owned-domain.example",
  "upstream": {
    "host": "192.0.2.55",
    "port": 8080
  },
  "description": "Reporting application"
}
```

Validate the inventory locally:

```bash
python scripts/generate.py \
  --inventory inventory/production.private.json \
  --mode production \
  --output build/production \
  --validate-only
```

The generator checks service IDs, hostname syntax, duplicate domains, backend host syntax, and port ranges before creating Nginx files.

## Security and operational notes

- The repository contains **no real company domains, internal addresses, credentials, or certificates**.
- `192.0.2.0/24` and `198.51.100.0/24` in the example inventory and README examples are documentation-only address ranges, not real backend IPs.
- `.example.com` is used as a documentation hostname. Replace it in a private, ignored inventory before production use.
- The backend hop is HTTP by default, matching a common private-network gateway design. Restrict backend ports to the gateway and protect the private network. If policy requires end-to-end TLS, configure HTTPS upstreams and trusted backend CA validation before use; do not simply disable certificate verification.
- HSTS is enabled on HTTPS virtual hosts. Confirm that the hostname is intended to remain HTTPS-only before enabling it for a real domain.
- The default request limit is `20r/s` per client address with a burst of 40. Tune it for the application workload; it is not a substitute for capacity planning or a WAF.
- Nginx Community does not actively probe upstream health by default. This project tests routes from the outside and passes application health endpoints through; it does not provide active upstream failover.
- Review upload size, WebSocket, streaming, timeout, and application-specific requirements before onboarding each service.
- The demo backend is intentionally minimal and is not an application template for production use.

## Troubleshooting

| Symptom | Likely cause | Check |
|---|---|---|
| `502 Bad Gateway` | Gateway cannot reach backend | Check backend IP/port, routing, firewall, and service state |
| `404` from backend | Application route is missing | Test the backend path directly from the gateway network |
| Wrong application appears | DNS or `server_name` mismatch | Check the requested hostname and generated virtual host |
| Certificate mismatch | Hostname missing from SAN certificate | Check Certbot certificate names and renewal logs |
| ACME HTTP-01 fails | DNS does not point to gateway or TCP/80 is blocked | Check DNS from outside and firewall/NAT rules |
| `nginx -t` fails | Invalid or conflicting configuration | Do not reload; restore the last known-good config |
| `429 Too Many Requests` from Nginx | Gateway request limit reached | Review client traffic and tune `limit_req` carefully |
| Docker Hub `429 Too Many Requests` in GitHub Actions | Docker Hub authentication or registry rate limiting | Confirm the repository variable and secret below; inspect the failed Docker pull step |

Useful checks on an Ubuntu gateway:

```bash
sudo nginx -t
sudo systemctl status nginx
sudo journalctl -u nginx --since "30 minutes ago"
sudo certbot certificates
sudo certbot renew --dry-run
```

## Development and tests

Run the local generator tests:

```bash
python -m unittest discover -s tests -v
python scripts/generate.py --inventory inventory/lab.json --mode lab --output build/lab
```

### GitHub Actions validation

The workflow at `.github/workflows/validate.yml` runs when code is pushed or a pull request is opened. It validates both sample inventories, runs the Python unit tests, generates and checks the lab TLS certificate, validates the Docker Compose configuration, starts the isolated 20-service lab, checks Nginx, and tests all 20 hostname-based routes.

The Docker integration stage pulls public base images from Docker Hub. To reduce anonymous pull throttling, the workflow authenticates to Docker Hub before starting the lab. Configure these two repository-level values:

| GitHub setting | Name | Value |
|---|---|---|
| **Settings → Secrets and variables → Actions → Variables** | `DOCKERHUB_USERNAME` | Your Docker Hub username |
| **Settings → Secrets and variables → Actions → Secrets** | `DOCKERHUB_TOKEN` | A Docker Hub personal access token with read-only access |

Create the token in Docker Hub's account security settings. Use a personal access token, not your Docker Hub account password. Do not place the token in this README, workflow file, or any committed file.

The local backend image `gateway-lab-backend:local` is built by `backend-01` and reused by the other 19 backend services. Those services use `pull_policy: never`, so Compose does not try to download this local-only image from Docker Hub. The public `nginx:1.28-alpine` image and the backend's `python:3.12-alpine` base image still need to be pulled from Docker Hub.

For pull requests created from a fork, GitHub does not provide repository secrets to the workflow. The Docker login and Docker integration steps are therefore skipped for forked pull requests; the inventory, Python, certificate, and Compose-configuration checks still run.

If Docker Hub continues returning `429` after credentials have been configured, the registry may be throttling requests from the runner's shared network address. This is separate from the Nginx request-rate limit. Review the Actions log and retry after the registry-side limit has cleared.

## Resume wording

Use wording that reflects the actual scope and do not describe the repository lab as a production deployment:

> **Centralized Nginx Reverse Proxy | Nginx, Linux, TLS, DNS** — Designed a centralized gateway architecture for multiple internal web services, consolidating TLS termination and hostname-based reverse proxy routing on a single VM. Automated virtual-host generation from a validated service inventory, added structured access logging and controlled configuration reloads, and documented certificate renewal and backend network restrictions.

## License

MIT. See [LICENSE](LICENSE).
