#!/usr/bin/env bash
set -Eeuo pipefail

REPO="/opt/rigauth"
BRANCH="finances/seat-integration"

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
sudo bash "$REPO/install-finances-schema.sh"

echo "Provisioning SeAT credentials and starting the finance worker..."
sudo bash "$REPO/deploy-finances-seat-sync.sh"

echo "Potchven Finance schema reset and first sync completed."
