# Security Policy

## Reporting a vulnerability

Do not publish sensitive infrastructure details in a public issue. Use GitHub's private vulnerability reporting feature when enabled for the repository, or contact the repository maintainer privately.

## Security expectations

- Never commit secrets, private keys, real internal IPs, or company DNS names.
- Keep backend ports reachable only from the gateway where possible.
- Validate Nginx configuration before every reload.
- Do not disable upstream certificate verification to work around TLS errors.
- Treat the local self-signed certificate as test-only.
