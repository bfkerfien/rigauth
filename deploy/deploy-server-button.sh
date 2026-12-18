#!/usr/bin/env bash
set -Eeuo pipefail

REPO="/opt/rigauth"
SEAT_DIR="/opt/seat-docker"
WEB="$SEAT_DIR/packages/eveseat/web"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="/root/rigauth-deploy-button-backup-$STAMP"
FRONT_CONTAINER="${SEAT_FRONT_CONTAINER:-rigauth-front-1}"
FILES=(
  "src/Http/routes.php"
  "src/Http/Controllers/DeployServerController.php"
  "src/Http/Routes/DeployServer.php"
  "src/resources/views/includes/sidebar.blade.php"
  "src/resources/views/deploy-server/index.blade.php"
)

[[ $EUID -eq 0 ]] || { echo "Run with sudo: sudo bash $REPO/deploy/deploy-server-button.sh"; exit 1; }
cd "$REPO"
[[ -d .git ]] || { echo "Missing Git checkout at $REPO."; exit 1; }

# Always deploy from GitHub main. Preserve other local branches (including finance
# work) and refuse to overwrite local modifications or divergent main history.
[[ -z "$(git status --porcelain)" ]] || {
  echo "STOP: $REPO has local changes. No files were changed."
  git status --short
  exit 1
}
git fetch --no-tags origin main:refs/remotes/origin/main
if git show-ref --verify --quiet refs/heads/main; then
  git switch main
else
  git switch --track -c main origin/main
fi
git pull --ff-only origin main
[[ "$(git branch --show-current)" == "main" ]] || {
  echo "STOP: deployment setup must run from main."
  exit 1
}

[[ -d "$WEB" ]] || { echo "Missing SeAT web source at $WEB."; exit 1; }
[[ -w "$WEB" ]] || { echo "SeAT web overlay is not writable on the host: $WEB"; exit 1; }
# Use the known SeAT front container, never an arbitrary worker or scheduler.
[[ -n "$FRONT_CONTAINER" ]] || {
  echo "Could not identify a running SeAT Laravel container."
  echo "No container was changed. Set SEAT_FRONT_CONTAINER to the correct running container ID/name and rerun."
  exit 1
}
docker inspect "$FRONT_CONTAINER" >/dev/null 2>&1 || { echo "Could not inspect SeAT front container: $FRONT_CONTAINER"; exit 1; }
docker exec "$FRONT_CONTAINER" sh -lc 'test -f artisan && php artisan --version' >/dev/null || { echo "Selected container is not a working SeAT Laravel container: $FRONT_CONTAINER"; exit 1; }

# SeAT 5 can load Seat\\Web classes from the persistent packages overlay through
# Composer's override autoload, or from vendor. Resolve the actual provider path
# at runtime instead of assuming either location.
PROVIDER_FILE="$(docker exec "$FRONT_CONTAINER" php artisan tinker --execute='echo (new ReflectionClass(\Seat\Web\WebServiceProvider::class))->getFileName();' | tail -n 1 | tr -d '\r')"
[[ -n "$PROVIDER_FILE" ]] || { echo "Could not resolve the active SeAT WebServiceProvider path."; exit 1; }

# Reflection returns a path inside the container, not on this host. The
# SeAT WebServiceProvider is in <package-root>/src, so resolve the package root
# from that path and validate the route entrypoint inside the container.
ACTIVE_WEB_ROOT="$(dirname "$(dirname "$PROVIDER_FILE")")"
docker exec "$FRONT_CONTAINER" test -f "$ACTIVE_WEB_ROOT/src/Http/routes.php" || {
  echo "Active provider package does not contain src/Http/routes.php: $ACTIVE_WEB_ROOT"
  echo "Provider reported by Laravel: $PROVIDER_FILE"
  exit 1
}
echo "Active SeAT web provider: $PROVIDER_FILE"
echo "Active SeAT web package: $ACTIVE_WEB_ROOT"

for rel in "${FILES[@]}"; do
  [[ -f "$REPO/custom/seat-web/$rel" ]] || { echo "Missing repository source: custom/seat-web/$rel"; exit 1; }
done

mkdir -p "$BACKUP"
for rel in "${FILES[@]}"; do
  mkdir -p "$BACKUP/$(dirname "$rel")"
  if [[ -f "$WEB/$rel" ]]; then cp -a "$WEB/$rel" "$BACKUP/$rel"; else touch "$BACKUP/$rel.__MISSING"; fi
done

rollback() {
  rc=$?
  if [[ $rc -ne 0 ]]; then
    echo "Deployment setup failed; restoring SeAT files from $BACKUP"
    for rel in "${FILES[@]}"; do
      if [[ -f "$BACKUP/$rel.__MISSING" ]]; then rm -f "$WEB/$rel"
      elif [[ -f "$BACKUP/$rel" ]]; then install -D -m 0644 "$BACKUP/$rel" "$WEB/$rel"; fi
    done
    docker exec "$FRONT_CONTAINER" php artisan route:clear >/dev/null 2>&1 || true
    docker exec "$FRONT_CONTAINER" php artisan view:clear >/dev/null 2>&1 || true
  fi
  exit "$rc"
}
trap rollback EXIT

for rel in "${FILES[@]}"; do
  install -D -m 0644 "$REPO/custom/seat-web/$rel" "$WEB/$rel"
done

# The active package is bind-mounted from the host overlay at $WEB. The
# container mount is read-only, so update the host source directly and do not
# use docker cp, which Docker rejects for this mount.
docker exec "$FRONT_CONTAINER" php artisan route:clear
docker exec "$FRONT_CONTAINER" php artisan view:clear
docker exec "$FRONT_CONTAINER" php artisan view:cache
ROUTES="$(docker exec "$FRONT_CONTAINER" php artisan route:list --path=deploy-server)"
printf '%s\n' "$ROUTES"
printf '%s\n' "$ROUTES" | grep -q 'deploy-server' || { echo "Deploy Server routes were not registered."; exit 1; }
# The SeAT API package independently registers api/v2/squads endpoints.
# The custom Web routes file intentionally omits the SeAT web Squads routes;
# only those web routes should block this installation.
if docker exec "$FRONT_CONTAINER" php artisan route:list --path=squads | grep -q 'seatcore::squads'; then
  echo "SeAT web Squads routes are still registered; refusing to finish."
  exit 1
fi

bash "$REPO/deploy/install-deploy-runner.sh"

# The runner installer restarts the front container to load the new environment.
# Clear Laravel's route cache AFTER restart: the container entrypoint may have
# rebuilt a stale route cache before the host overlay was re-read.
docker exec "$FRONT_CONTAINER" php artisan route:clear
docker exec "$FRONT_CONTAINER" php artisan view:clear
docker exec "$FRONT_CONTAINER" php artisan view:cache

# Verify the live routes only after rebuilding the cache on the restarted app.
POST_RESTART_ROUTES="$(docker exec "$FRONT_CONTAINER" php artisan route:list --path=deploy-server)"
printf '%s\\n' "$POST_RESTART_ROUTES"
printf '%s\\n' "$POST_RESTART_ROUTES" | grep -q 'seatcore::deploy-server' || {
  echo "Deploy Server routes are missing after restart and route-cache rebuild."
  exit 1
}
echo "SUCCESS: Deploy Server routes and views are installed on $FRONT_CONTAINER."
echo "The sidebar entry is enabled for accounts linked to Ipowimo or Turaneau."
echo "Backup retained at $BACKUP"
SUCCESS=1
trap - EXIT
