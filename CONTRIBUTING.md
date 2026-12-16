# Contributing

Contributions are welcome. Keep changes reproducible and safe for public repositories.

## Before opening a pull request

1. Do not add company hostnames, internal IP addresses, credentials, tokens, private keys, or certificates.
2. Add or update tests when changing inventory validation or configuration generation.
3. Run `python -m unittest discover -s tests -v`.
4. Generate the local Nginx config and run `nginx -t` (or the Docker-based validation workflow).
5. Update the README when behavior, defaults, or deployment steps change.

## Service inventory rules

- Use a lowercase slug for `id`.
- Use a valid FQDN for `domain`.
- Use an IPv4/IPv6 address or a valid DNS hostname for `upstream.host`.
- Use an integer TCP port from 1 to 65535.
- Keep examples within documentation-only domains and address ranges.

## Pull requests

Explain the operational problem being solved, the expected behavior, how it was tested, and any change to security assumptions.
