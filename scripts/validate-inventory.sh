#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
INVENTORY="${1:-inventory/production.example.json}"
python3 scripts/generate.py --inventory "$INVENTORY" --mode production --output build/validation --validate-only
