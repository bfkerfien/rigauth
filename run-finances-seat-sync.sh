#!/usr/bin/env bash
set -Eeuo pipefail

REPO="/opt/rigauth"
RUNTIME="/opt/potchven-finances-sync-runtime"
ENV_FILE="/etc/potchven-finances-seat-sync.env"
IMAGE="node:22-bookworm-slim"
DB_CONTAINER="${SEAT_DB_CONTAINER:-rigauth-mariadb-1}"
OUTBOUND_NETWORK="bridge"
WORKER="$REPO/finance-sync/sync-finances-seat-db.js"
BOOTSTRAP="$REPO/finance-sync/bootstrap-finances-from-seat.js"
MODE="${1:-sync}"
if [[ "$MODE" == "--bootstrap-only" ]]; then
  ENTRYPOINT="/app/bootstrap-finances-from-seat.js"
else
  ENTRYPOINT="/app/sync-finances-seat-db.js"
fi
CONTAINER_NAME="potchven-finance-sync-$$"

[[ -f "$ENV_FILE" ]] || { echo "ERROR: private sync environment is missing; run deploy-finances-seat-sync.sh"; exit 1; }
[[ -f "$WORKER" ]] || { echo "ERROR: finance sync worker missing: $WORKER"; exit 1; }
[[ -f "$BOOTSTRAP" ]] || { echo "ERROR: finance bootstrap missing: $BOOTSTRAP"; exit 1; }
[[ -d "$RUNTIME/node_modules/mysql2" ]] || { echo "ERROR: mysql2 runtime dependency missing; run deploy-finances-seat-sync.sh"; exit 1; }
docker inspect "$DB_CONTAINER" >/dev/null 2>&1 || { echo "ERROR: SeAT MariaDB container is not running: $DB_CONTAINER"; exit 1; }
DB_NETWORK="$(docker inspect -f '{{range $name, $_ := .NetworkSettings.Networks}}{{println $name}}{{end}}' "$DB_CONTAINER" | head -n 1 | tr -d '[:space:]')"
[[ -n "$DB_NETWORK" ]] || { echo "ERROR: could not determine Docker network for $DB_CONTAINER"; exit 1; }
docker network inspect "$OUTBOUND_NETWORK" >/dev/null 2>&1 || { echo "ERROR: outbound Docker bridge is missing: $OUTBOUND_NETWORK"; exit 1; }

cleanup() {
  docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker create --name "$CONTAINER_NAME" --network "$OUTBOUND_NETWORK" \
  --env-file "$ENV_FILE" \
  -e NODE_PATH=/runtime/node_modules \
  -v "$WORKER:/app/sync-finances-seat-db.js:ro" \
  -v "$BOOTSTRAP:/app/bootstrap-finances-from-seat.js:ro" \
  -v "$RUNTIME:/runtime:ro" \
  "$IMAGE" node "$ENTRYPOINT" >/dev/null

docker network connect "$DB_NETWORK" "$CONTAINER_NAME"
docker start --attach "$CONTAINER_NAME"
