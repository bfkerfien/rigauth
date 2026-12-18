#!/usr/bin/env bash
set -Eeuo pipefail

REPO="/opt/rigauth"
STACK_DIR="/opt/seat-docker"
PACKAGES_DIR="$STACK_DIR/packages"
WEB_OVERLAY="$PACKAGES_DIR/eveseat/web"
FRONT_CONTAINER="${RIGAUTH_FRONT_CONTAINER:-rigauth-front-1}"
PROJECT="rigauth"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="/root/rigauth-deploy-$STAMP"
BOOTSTRAP_RUNNER=0
DEPLOY_STARTED=0
SUCCESS=0

if [[ "${1:-}" == "--install-runner" ]]; then
  BOOTSTRAP_RUNNER=1
elif [[ "$#" -gt 0 ]]; then
  echo "Usage: sudo bash $REPO/deploy/deploy-rigauth.sh [--install-runner]" >&2
  exit 2
fi

compose() {
  docker compose --project-name "$PROJECT" --project-directory "$STACK_DIR" \
    -f "$STACK_DIR/docker-compose.yml" \
    -f "$STACK_DIR/docker-compose.mariadb.yml" \
    -f "$REPO/deploy/docker-compose.rigauth.yml" "$@"
}

stop() {
  echo "STOP: $*" >&2
  exit 1
}

rollback() {
  rc=$?
  if [[ "$SUCCESS" -eq 0 && "$DEPLOY_STARTED" -eq 1 && -s "$BACKUP/packages.tar.gz" ]]; then
    echo
    echo "Deployment failed. Restoring the previous application packages."
    rm -rf "$PACKAGES_DIR/eveseat/web" "$PACKAGES_DIR/assetmgr" "$PACKAGES_DIR/seat-ship-production" "$PACKAGES_DIR/override.json"
    tar -xzf "$BACKUP/packages.tar.gz" -C "$PACKAGES_DIR" || true
    docker exec "$FRONT_CONTAINER" php artisan route:clear >/dev/null 2>&1 || true
    docker exec "$FRONT_CONTAINER" php artisan view:clear >/dev/null 2>&1 || true
    docker compose --project-name "$PROJECT" --project-directory "$STACK_DIR" \
      -f "$STACK_DIR/docker-compose.yml" \
      -f "$STACK_DIR/docker-compose.mariadb.yml" \
      -f "$REPO/deploy/docker-compose.rigauth.yml" restart front worker scheduler >/dev/null 2>&1 || true
    echo "Application files restored. Database backup retained at $BACKUP/database.sql"
    echo "Any completed additive migrations are retained; no destructive rollback was attempted."
  fi
  exit "$rc"
}
trap rollback EXIT

[[ "$EUID" -eq 0 ]] || stop "Run this deployment with sudo."
[[ -d "$REPO/.git" ]] || stop "Git checkout not found at $REPO."
[[ "$(git -C "$REPO" remote get-url origin)" == "https://github.com/bfkerfien/rigauth.git" ]] || stop "The repository origin does not match the approved Rigauth repository."
[[ -z "$(git -C "$REPO" status --porcelain)" ]] || {
  git -C "$REPO" status --short
  stop "The repository has local changes. Nothing was deployed."
}
[[ -f "$STACK_DIR/docker-compose.yml" && -f "$STACK_DIR/docker-compose.mariadb.yml" && -f "$STACK_DIR/.env" ]] || stop "The existing application stack files or environment file are missing."
[[ -d "$WEB_OVERLAY" && -w "$WEB_OVERLAY" ]] || stop "The writable application package overlay is missing."
[[ -d "$PACKAGES_DIR/assetmgr" && -d "$PACKAGES_DIR/seat-ship-production" ]] || stop "A required installed package directory is missing."
[[ -f "$REPO/deploy/docker-compose.rigauth.yml" && -f "$REPO/seat-docker-override.json" ]] || stop "A required deployment configuration file is missing."

git -C "$REPO" fetch --no-tags origin main:refs/remotes/origin/main
if git -C "$REPO" show-ref --verify --quiet refs/heads/main; then
  git -C "$REPO" switch main
else
  git -C "$REPO" switch --track -c main origin/main
fi
git -C "$REPO" pull --ff-only origin main
[[ "$(git -C "$REPO" branch --show-current)" == "main" ]] || stop "Deployment must run from main."
[[ "$(git -C "$REPO" rev-parse HEAD)" == "$(git -C "$REPO" rev-parse origin/main)" ]] || stop "Local main does not exactly match GitHub main."
bash -n "$REPO/deploy/deploy-rigauth.sh"
python3 -c 'import ast,pathlib,sys; ast.parse(pathlib.Path(sys.argv[1]).read_text())' "$REPO/deploy/rigauth-deploy-runner.py"

compose config --quiet
docker inspect "$FRONT_CONTAINER" >/dev/null 2>&1 || stop "The running front application container was not found."
docker exec "$FRONT_CONTAINER" sh -lc 'test -f artisan && php artisan --version' >/dev/null || stop "The selected front container is not a working Laravel application."

for service in front worker scheduler mariadb; do
  compose ps --status running --services | grep -qx "$service" || stop "Required service '$service' is not running."
done

PROVIDER_FILE="$(docker exec "$FRONT_CONTAINER" php artisan tinker --execute='echo (new ReflectionClass(\Seat\Web\WebServiceProvider::class))->getFileName();' | tail -n 1 | tr -d '\r')"
[[ -n "$PROVIDER_FILE" ]] || stop "Could not resolve the active application provider."
ACTIVE_WEB_ROOT="$(dirname "$(dirname "$PROVIDER_FILE")")"
docker exec "$FRONT_CONTAINER" test -f "$ACTIVE_WEB_ROOT/src/Http/routes.php" || stop "The active package does not contain the expected route entry point."
[[ "$ACTIVE_WEB_ROOT" == */packages/eveseat/web ]] || stop "The active package is not using the expected persistent host overlay: $ACTIVE_WEB_ROOT"

MOUNT_SOURCE="$(docker inspect "$FRONT_CONTAINER" | python3 -c 'import json,sys; d=json.load(sys.stdin)[0]; ms=d.get("Mounts",[]); print(next((m.get("Source","") for m in ms if m.get("Destination")=="/var/www/seat/packages"), ""))')"
[[ -n "$MOUNT_SOURCE" ]] || stop "The active package directory is not backed by the expected host package mount."
[[ "$(realpath "$MOUNT_SOURCE")" == "$(realpath "$PACKAGES_DIR")" ]] || stop "The active package mount source does not match $PACKAGES_DIR."

DB_NAME="$(docker exec "$FRONT_CONTAINER" printenv DB_DATABASE)"
DB_USER="$(docker exec "$FRONT_CONTAINER" printenv DB_USERNAME)"
DB_PASSWORD="$(docker exec "$FRONT_CONTAINER" printenv DB_PASSWORD)"
[[ -n "$DB_NAME" && -n "$DB_USER" && -n "$DB_PASSWORD" ]] || stop "Could not read the application database connection settings."
DB_CONTAINER="$(compose ps -q mariadb)"
[[ -n "$DB_CONTAINER" ]] || stop "Could not identify the database container."

[[ ! -e "$BACKUP" ]] || stop "A backup directory already exists for this timestamp."
mkdir -p "$BACKUP"
chmod 0700 "$BACKUP"
tar -czf "$BACKUP/packages.tar.gz" -C "$PACKAGES_DIR" eveseat/web assetmgr seat-ship-production override.json
docker exec -e MYSQL_PWD="$DB_PASSWORD" -e RIGAUTH_DB_USER="$DB_USER" -e RIGAUTH_DB_NAME="$DB_NAME" "$DB_CONTAINER" sh -lc '
  if command -v mariadb-dump >/dev/null 2>&1; then DUMP=mariadb-dump;
  elif command -v mysqldump >/dev/null 2>&1; then DUMP=mysqldump;
  else echo "No database dump utility is installed." >&2; exit 127; fi
  exec "$DUMP" --single-transaction --skip-lock-tables --no-tablespaces -u "$RIGAUTH_DB_USER" "$RIGAUTH_DB_NAME"
' > "$BACKUP/database.sql"
[[ -s "$BACKUP/database.sql" ]] || stop "Database backup failed or was empty. No application files were changed."
chmod 0600 "$BACKUP/database.sql"
echo "Pre-deployment backup: $BACKUP"

DEPLOY_STARTED=1

# Install every tracked application module from the single canonical source tree.
cp -a "$REPO/custom/seat-web/." "$WEB_OVERLAY/"
cp -a "$REPO/custom/assetmgr/." "$PACKAGES_DIR/assetmgr/"
cp -a "$REPO/custom/seat-ship-production/." "$PACKAGES_DIR/seat-ship-production/"
install -m 0644 "$REPO/seat-docker-override.json" "$PACKAGES_DIR/override.json"

# Remove the retired generated ship tree; the current planner builds it from tracked data.
rm -f "$WEB_OVERLAY/src/resources/views/reactions/ship-tree.blade.php"

# Lint every tracked PHP source file in the live PHP runtime before migration or cache work.
ACTIVE_PACKAGES_ROOT="$(dirname "$(dirname "$ACTIVE_WEB_ROOT")")"
while IFS= read -r source_file; do
  relative_path="${source_file#"$REPO/custom/seat-web/"}"
  docker exec "$FRONT_CONTAINER" php -l "$ACTIVE_WEB_ROOT/$relative_path" >/dev/null
done < <(find "$REPO/custom/seat-web" -type f -name '*.php' | sort)
while IFS= read -r source_file; do
  relative_path="${source_file#"$REPO/custom/assetmgr/"}"
  docker exec "$FRONT_CONTAINER" php -l "$ACTIVE_PACKAGES_ROOT/assetmgr/$relative_path" >/dev/null
done < <(find "$REPO/custom/assetmgr" -type f -name '*.php' | sort)
while IFS= read -r source_file; do
  relative_path="${source_file#"$REPO/custom/seat-ship-production/"}"
  docker exec "$FRONT_CONTAINER" php -l "$ACTIVE_PACKAGES_ROOT/seat-ship-production/$relative_path" >/dev/null
done < <(find "$REPO/custom/seat-ship-production" -type f -name '*.php' | sort)

docker exec "$FRONT_CONTAINER" php artisan config:clear
docker exec "$FRONT_CONTAINER" php artisan route:clear
docker exec "$FRONT_CONTAINER" php artisan view:clear

# Explicitly include both tracked custom migration directories. Relying only on
# provider auto-discovery can omit older migrations from the package overlay.
WEB_MIGRATIONS="$ACTIVE_WEB_ROOT/src/database/migrations"
ASSETMGR_MIGRATIONS="$ACTIVE_PACKAGES_ROOT/assetmgr/database/migrations"
MIGRATION_PATH_ARGS=(--path="$WEB_MIGRATIONS")
if docker exec "$FRONT_CONTAINER" test -d "$ASSETMGR_MIGRATIONS"; then
  MIGRATION_PATH_ARGS+=(--path="$ASSETMGR_MIGRATIONS")
fi

# Run all migrations registered by the application and the explicit custom paths.
docker exec "$FRONT_CONTAINER" php artisan migrate "${MIGRATION_PATH_ARGS[@]}" --force

MIGRATION_STATUS="$(docker exec "$FRONT_CONTAINER" php artisan migrate:status "${MIGRATION_PATH_ARGS[@]}" 2>&1)" || {
  echo "$MIGRATION_STATUS"
  stop "Could not verify migration status."
}
while IFS= read -r migration_file; do
  migration_name="$(basename "$migration_file" .php)"
  printf '%s\n' "$MIGRATION_STATUS" | grep -Fq "$migration_name" || stop "Migration is not registered after deployment: $migration_name"
done < <(find "$REPO/custom/seat-web/src/database/migrations" "$REPO/custom/assetmgr/database/migrations" -type f -name '*.php' 2>/dev/null | sort)

# Verify every application area is registered before restarting live services.
for route_path in fittings reactions pi market potchven-finances mining cookbook divine-reign exploration deploy-server assetmgr production; do
  route_output="$(docker exec "$FRONT_CONTAINER" php artisan route:list --path="$route_path" 2>&1)" || {
    echo "$route_output"
    stop "Route verification failed for $route_path."
  }
  printf '%s\n' "$route_output" | grep -Fq "$route_path" || {
    echo "$route_output"
    stop "No routes were registered for $route_path."
  }
done

ARTISAN_COMMANDS="$(docker exec "$FRONT_CONTAINER" php artisan list --raw 2>&1)" || stop "Could not inspect registered background commands."
printf '%s\n' "$ARTISAN_COMMANDS" | grep -q '^assetmgr:' || stop "Asset Manager background commands were not registered."
for artisan_command in assetmgr:sync-finance-ledger assetmgr:reconcile-finance-sessions assetmgr:import-planetary-sde; do
  printf '%s\n' "$ARTISAN_COMMANDS" | grep -Fqx "$artisan_command" || stop "Required command is not registered: $artisan_command"
done

docker exec "$FRONT_CONTAINER" php artisan view:cache

if [[ "$BOOTSTRAP_RUNNER" -eq 1 ]]; then
  bash "$REPO/deploy/install-deploy-runner.sh"
fi

# Reload all application processes so controllers, providers, queued jobs and schedules
# are running the same revision.
compose restart front worker scheduler

for service in front worker scheduler; do
  compose ps --status running --services | grep -qx "$service" || stop "Service '$service' did not return to running state."
done

docker exec "$FRONT_CONTAINER" php artisan route:list --path=deploy-server | grep -q 'deploy-server' || stop "Deploy control routes are missing after restart."
docker exec "$FRONT_CONTAINER" php artisan view:cache

echo
echo "SUCCESS: Rigauth application deployment completed from main."
echo "Deployed together: web modules, Asset Manager, ship production, routes, views, package migrations and background command registrations."
echo "Front, worker and scheduler services were restarted."
echo "Database and package backup retained at $BACKUP"
if [[ "$BOOTSTRAP_RUNNER" -eq 1 ]]; then
  echo "The unified Deploy Rigauth control and restricted host runner were installed."
fi

SUCCESS=1
trap - EXIT
