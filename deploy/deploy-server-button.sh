#!/usr/bin/env bash
set -Eeuo pipefail

REPO="/opt/rigauth"
SEAT_DIR="/opt/seat-docker"
WEB="$SEAT_DIR/packages/eveseat/web"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="/root/rigauth-deploy-button-backup-$STAMP"
FRONT_CONTAINER="${SEAT_FRONT_CONTAINER:-}"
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
if [[ -z "$FRONT_CONTAINER" ]]; then
  FRONT_CONTAINER="$(docker compose -f "$SEAT_DIR/docker-compose.yml" ps -q --status running front 2>/dev/null | head -n1)"
fi
[[ -n "$FRONT_CONTAINER" ]] || {
  echo "SeAT front service is not running in $SEAT_DIR/docker-compose.yml."
  echo "Start the existing SeAT front service, then rerun this setup."
  exit 1
}
docker inspect "$FRONT_CONTAINER" >/dev/null 2>&1 || { echo "Could not inspect SeAT front container ID: $FRONT_CONTAINER"; exit 1; }
docker exec "$FRONT_CONTAINER" php artisan --version >/dev/null || { echo "SeAT front is not responding to Artisan."; exit 1; }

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

docker exec "$FRONT_CONTAINER" php artisan route:clear
docker exec "$FRONT_CONTAINER" php artisan view:clear
docker exec "$FRONT_CONTAINER" php artisan view:cache
ROUTES="$(docker exec "$FRONT_CONTAINER" php artisan route:list --path=deploy-server)"
printf '%s\n' "$ROUTES"
printf '%s\n' "$ROUTES" | grep -q 'deploy-server' || { echo "Deploy Server routes were not registered."; exit 1; }
if docker exec "$FRONT_CONTAINER" php artisan route:list --path=squads | grep -q 'squads'; then
  echo "Squads routes are still registered; refusing to finish."
  exit 1
fi

bash "$REPO/deploy/install-deploy-runner.sh"

echo "Deploy Server controls installed. Squads navigation and routes are disabled."
echo "Backup retained at $BACKUP"
SUCCESS=1
trap - EXIT
