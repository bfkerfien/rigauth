#!/usr/bin/env bash
set -Eeuo pipefail

REPO="/opt/rigauth"
[[ "$EUID" -eq 0 ]] || {
  echo "Run with sudo: sudo bash $REPO/deploy/deploy-server-button.sh" >&2
  exit 1
}
[[ -f "$REPO/deploy/deploy-rigauth.sh" ]] || {
  echo "Unified Rigauth deployment script is missing." >&2
  exit 1
}

# Bootstrap the restricted runner and deploy the complete application.
exec bash "$REPO/deploy/deploy-rigauth.sh" --install-runner
