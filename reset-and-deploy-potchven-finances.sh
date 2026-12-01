#!/usr/bin/env bash
set -Eeuo pipefail

REPO="/opt/rigauth"
BRANCH="finances/seat-integration"

if [[ "$EUID" -ne 0 ]]; then
  echo "STOP: run this script as root (sudo is not installed on this server)."
  exit 1
fi
[[ -d "$REPO/.git" ]] || { echo "STOP: $REPO is not a Git checkout"; exit 1; }
cd "$REPO"

echo "Updating the finance integration branch..."
git fetch origin "$BRANCH"
CURRENT="$(git branch --show-current)"
if [[ "$CURRENT" != "$BRANCH" ]]; then
  git switch "$BRANCH"
fi
git pull --ff-only origin "$BRANCH"

echo "Resetting only the Potchven Finance fin_* schema..."
bash "$REPO/install-finances-schema.sh"

echo "Provisioning SeAT credentials and starting the finance worker..."
bash "$REPO/deploy-finances-seat-sync.sh"

echo "Potchven Finance schema reset and first sync completed."
