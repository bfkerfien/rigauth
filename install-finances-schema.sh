#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCHEMA="$ROOT/database/potchven-finances-schema.sql"
DB_CONTAINER="${SEAT_DB_CONTAINER:-rigauth-mariadb-1}"
FRONT_CONTAINER="${SEAT_FRONT_CONTAINER:-rigauth-front-1}"
DB_NAME="${SEAT_DATABASE:-$(docker exec "$FRONT_CONTAINER" printenv DB_DATABASE 2>/dev/null || printf seat)}"
BACKUP_DIR="${FINANCE_BACKUP_DIR:-/root}"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$BACKUP_DIR/seat-before-finance-reset-$STAMP.sql"
[[ -f "$SCHEMA" ]] || { echo "Missing schema: $SCHEMA"; exit 1; }
docker inspect "$DB_CONTAINER" >/dev/null 2>&1 || { echo "MariaDB container not found: $DB_CONTAINER"; exit 1; }
[[ -n "$DB_NAME" ]] || { echo "Could not determine SeAT database name"; exit 1; }
DB_ROOT_PASSWORD="${MYSQL_ROOT_PASSWORD:-${MARIADB_ROOT_PASSWORD:-}}"
if [[ -z "$DB_ROOT_PASSWORD" ]]; then
  read -r -s -p "SeAT MariaDB root password: " DB_ROOT_PASSWORD; echo
fi
trap 'unset DB_ROOT_PASSWORD' EXIT
mkdir -p "$BACKUP_DIR"
echo "Backing up SeAT database '$DB_NAME' to $BACKUP"
docker exec -e MYSQL_PWD="$DB_ROOT_PASSWORD" "$DB_CONTAINER" mariadb-dump -u root --single-transaction --routines --triggers "$DB_NAME" > "$BACKUP"
chmod 600 "$BACKUP"
echo "Dropping ONLY existing fin_* tables (all other SeAT data is untouched)..."
TABLES="$(docker exec -e MYSQL_PWD="$DB_ROOT_PASSWORD" "$DB_CONTAINER" mariadb -u root -N -e "SELECT table_name FROM information_schema.tables WHERE table_schema='''${DB_NAME}''' AND table_name LIKE 'fin\\\\_%'")"
{
  echo "SET FOREIGN_KEY_CHECKS=0;"
  while IFS= read -r table; do
    [[ -n "$table" ]] && printf 'DROP TABLE IF EXISTS `%s`;\n' "$table"
  done <<< "$TABLES"
  echo "SET FOREIGN_KEY_CHECKS=1;"
} | docker exec -i -e MYSQL_PWD="$DB_ROOT_PASSWORD" "$DB_CONTAINER" mariadb -u root "$DB_NAME"
echo "Creating fresh Potchven Finance tables..."
docker exec -i -e MYSQL_PWD="$DB_ROOT_PASSWORD" "$DB_CONTAINER" mariadb -u root "$DB_NAME" < "$SCHEMA"
echo "Schema created successfully."
echo "Full pre-reset backup: $BACKUP"
echo "Next: run bash ./deploy-finances-seat-sync.sh to provision the three SeAT characters and start live syncing."
