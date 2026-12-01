#!/usr/bin/env bash
set -Eeuo pipefail
REPO="/opt/rigauth"
ENV_FILE="/etc/potchven-finances-seat-sync.env"
RUNTIME="/opt/potchven-finances-sync-runtime"
IMAGE="node:22-bookworm-slim"
SEAT_CONTAINER="${SEAT_FRONT_CONTAINER:-rigauth-front-1}"
DB_CONTAINER="${SEAT_DB_CONTAINER:-rigauth-mariadb-1}"

[[ "$EUID" -eq 0 ]] || { echo "STOP: run this script as root"; exit 1; }
[[ -f "$REPO/finance-sync/sync-finances-seat-db.js" ]] || { echo "STOP: finance sync worker missing"; exit 1; }
[[ -f "$REPO/finance-sync/bootstrap-finances-from-seat.js" ]] || { echo "STOP: finance bootstrap missing"; exit 1; }
docker inspect "$SEAT_CONTAINER" >/dev/null 2>&1 || { echo "STOP: SeAT front container is not running: $SEAT_CONTAINER"; exit 1; }
docker inspect "$DB_CONTAINER" >/dev/null 2>&1 || { echo "STOP: SeAT MariaDB container is not running: $DB_CONTAINER"; exit 1; }

EVE_CLIENT_ID="$(docker exec "$SEAT_CONTAINER" printenv EVE_CLIENT_ID)"
EVE_CLIENT_SECRET="$(docker exec "$SEAT_CONTAINER" printenv EVE_CLIENT_SECRET)"
DB_USER="$(docker exec "$SEAT_CONTAINER" printenv DB_USERNAME)"
DB_PASS="$(docker exec "$SEAT_CONTAINER" printenv DB_PASSWORD)"
DB_NAME="$(docker exec "$SEAT_CONTAINER" printenv DB_DATABASE)"
[[ -n "$EVE_CLIENT_ID" && -n "$EVE_CLIENT_SECRET" ]] || { echo "STOP: SeAT EVE_CLIENT_ID/EVE_CLIENT_SECRET are not available in the front container"; exit 1; }
[[ -n "$DB_USER" && -n "$DB_PASS" && -n "$DB_NAME" ]] || { echo "STOP: could not read SeAT DB settings"; exit 1; }

install -d -m 0700 "$RUNTIME" "$(dirname "$ENV_FILE")"
KEY=""
if [[ -f "$ENV_FILE" ]]; then
  KEY="$(sed -n 's/^TOKEN_ENCRYPTION_KEY=//p' "$ENV_FILE" | head -n 1)"
fi
if [[ ! "$KEY" =~ ^[A-Fa-f0-9]{64}$ ]]; then
  KEY="$(openssl rand -hex 32)"
fi
TMP="$(mktemp)"
trap 'rm -f "$TMP"; unset EVE_CLIENT_SECRET DB_PASS' EXIT
{
  printf 'TOKEN_ENCRYPTION_KEY=%s\n' "$KEY"
  printf 'EVE_CLIENT_ID=%s\n' "$EVE_CLIENT_ID"
  printf 'EVE_CLIENT_SECRET=%s\n' "$EVE_CLIENT_SECRET"
  printf 'FIN_DB_HOST=%s\n' "$DB_CONTAINER"
  printf 'FIN_DB_PORT=3306\n'
  printf 'FIN_DB_NAME=%s\n' "$DB_NAME"
  printf 'FIN_DB_USER=%s\n' "$DB_USER"
  printf 'FIN_DB_PASSWORD=%s\n' "$DB_PASS"
  printf 'FIN_CORP_EVE_ID=98843282\n'
} > "$TMP"
install -m 0600 "$TMP" "$ENV_FILE"

echo "Installing mysql2 into the persistent Node runtime..."
docker run --rm -v "$RUNTIME:/runtime" "$IMAGE" npm install --prefix /runtime --omit=dev mysql2@^3

install -m 0750 "$REPO/run-finances-seat-sync.sh" /usr/local/sbin/potchven-finance-sync
install -m 0644 "$REPO/deploy/potchven-finances-seat-sync.service" /etc/systemd/system/potchven-finances-seat-sync.service
install -m 0644 "$REPO/deploy/potchven-finances-seat-sync.timer" /etc/systemd/system/potchven-finances-seat-sync.timer
systemctl daemon-reload

echo "Provisioning the three configured characters from SeAT's existing ESI refresh tokens..."
/usr/local/sbin/potchven-finance-sync --bootstrap-only
echo "Running the first live wallet/assets sync..."
/usr/local/sbin/potchven-finance-sync

echo "Enabling the 15-minute finance sync timer..."
systemctl enable --now potchven-finances-seat-sync.timer
echo "Private sync configuration installed at $ENV_FILE (mode 0600)."
echo "Node runtime dependencies installed at $RUNTIME."
