#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "\${BASH_SOURCE[0]}")" && pwd)"
SCHEMA="$ROOT/database/potchven-finances-schema.sql"
DB_CONTAINER="\${SEAT_DB_CONTAINER:-rigauth-mariadb-1}"
FRONT_CONTAINER="\${SEAT_FRONT_CONTAINER:-rigauth-front-1}"
BACKUP_DIR="\${FINANCE_BACKUP_DIR:-/root}"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$BACKUP_DIR/seat-before-finance-reset-$STAMP"

[[ -f "$SCHEMA" ]] || { echo "STOP: missing schema: $SCHEMA"; exit 1; }
docker inspect "$DB_CONTAINER" >/dev/null 2>&1 || { echo "STOP: MariaDB container not found: $DB_CONTAINER"; exit 1; }
docker inspect "$FRONT_CONTAINER" >/dev/null 2>&1 || { echo "STOP: SeAT front container not found: $FRONT_CONTAINER"; exit 1; }

DB_NAME="$(docker exec "$FRONT_CONTAINER" printenv DB_DATABASE)"
DB_USER="$(docker exec "$FRONT_CONTAINER" printenv DB_USERNAME)"
DB_PASS="$(docker exec "$FRONT_CONTAINER" printenv DB_PASSWORD)"
[[ -n "$DB_NAME" && -n "$DB_USER" && -n "$DB_PASS" ]] || { echo "STOP: could not read SeAT database settings"; exit 1; }
trap 'unset DB_PASS' EXIT

echo "Checking SeAT database account permissions..."
docker exec -e MYSQL_PWD="$DB_PASS" "$DB_CONTAINER" mariadb -u "$DB_USER" "$DB_NAME" -N -e "SELECT 1" >/dev/null
CHECK_TABLE="__potchven_finance_permission_check_$$"
docker exec -e MYSQL_PWD="$DB_PASS" "$DB_CONTAINER" mariadb -u "$DB_USER" "$DB_NAME" -e "CREATE TABLE \`$CHECK_TABLE\` (id INT); DROP TABLE \`$CHECK_TABLE\`;"
mkdir -p "$BACKUP_DIR"
echo "Backing up SeAT database '$DB_NAME' to $BACKUP"
docker exec -e MYSQL_PWD="$DB_PASS" "$DB_CONTAINER" mariadb-dump -u "$DB_USER" --single-transaction --routines --triggers "$DB_NAME" > "$BACKUP"
[[ -s "$BACKUP" ]] || { echo "STOP: database backup is empty; no finance tables were changed"; exit 1; }
chmod 600 "$BACKUP"

echo "Dropping ONLY existing fin_* tables (all other SeAT data is untouched)..."
TABLES="$(docker exec -e MYSQL_PWD="$DB_PASS" "$DB_CONTAINER" mariadb -u "$DB_USER" -N -e "SELECT table_name FROM information_schema.tables WHERE table_schema='\${DB_NAME}' AND table_name LIKE 'fin\\\\_%'")"
{
  echo "SET FOREIGN_KEY_CHECKS=0;"
  while IFS= read -r table; do
    [[ -n "$table" ]] && printf 'DROP TABLE IF EXISTS \`%s\`;\n' "$table"
  done <<< "$TABLES"
  echo "SET FOREIGN_KEY_CHECKS=1;"
} | docker exec -i -e MYSQL_PWD="$DB_PASS" "$DB_CONTAINER" mariadb -u "$DB_USER" "$DB_NAME"

echo "Creating fresh Potchven Finance tables..."
docker exec -i -e MYSQL_PWD="$DB_PASS" "$DB_CONTAINER" mariadb -u "$DB_USER" "$DB_NAME" < "$SCHEMA"
echo "Schema created successfully."
echo "Full pre-reset backup: $BACKUP"
echo "Next: run bash ./deploy-finances-seat-sync.sh to provision the three SeAT characters and start live syncing."
