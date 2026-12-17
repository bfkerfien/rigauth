#!/usr/bin/env bash
set -Eeuo pipefail

REPO=/opt/rigauth
SEAT_DIR=/opt/seat-docker
COMPOSE_PROJECT=rigauth
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="/root/rigauth-seat-backup-$STAMP"

compose() {
  docker compose --project-name "$COMPOSE_PROJECT" --project-directory "$SEAT_DIR" \
    -f "$SEAT_DIR/docker-compose.yml" \
    -f "$SEAT_DIR/docker-compose.mariadb.yml" \
    -f "$REPO/deploy/docker-compose.rigauth.yml" "$@"
}

[[ "$(id -u)" -eq 0 ]] || { echo "Run this deployment as root."; exit 1; }
[[ -d "$REPO/.git" && "$(git -C "$REPO" remote get-url origin)" == "https://github.com/bfkerfien/rigauth.git" ]] || {
  echo "STOP: /opt/rigauth is not the Rig Auth GitHub checkout."; exit 1;
}
[[ -f "$SEAT_DIR/docker-compose.yml" && -f "$SEAT_DIR/docker-compose.mariadb.yml" && -f "$SEAT_DIR/.env" ]] || {
  echo "STOP: the existing SeAT Docker files or server .env are missing."; exit 1;
}
[[ -d "$SEAT_DIR/packages/eveseat/web" ]] || {
  echo "STOP: expected SeAT web package directory is missing."; exit 1;
}
docker network inspect traefik >/dev/null 2>&1 || {
  echo "STOP: existing Traefik network is missing."; exit 1;
}
grep -q '^DB_HOST=mariadb$' "$SEAT_DIR/.env" || {
  echo "STOP: SeAT .env does not point to its isolated MariaDB service."; exit 1;
}
grep -q '^DB_DATABASE=seat$' "$SEAT_DIR/.env" || {
  echo "STOP: SeAT database name differs from the isolated Rig Auth database."; exit 1;
}
grep -q '^DB_PASSWORD=.' "$SEAT_DIR/.env" || {
  echo "STOP: SeAT database password is empty."; exit 1;
}

mkdir -p "$BACKUP"
cp -a "$SEAT_DIR/.env" "$BACKUP/seat.env"
if [[ -d "$SEAT_DIR/packages" ]]; then
  cp -a "$SEAT_DIR/packages" "$BACKUP/packages"
fi
echo "Deployment backup: $BACKUP"

python3 - "$SEAT_DIR/.env" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
lines = path.read_text().splitlines()
updates = {
    "SEAT_DOMAIN": "triglavianconsortium.com",
    "APP_URL": "https://triglavianconsortium.com",
    "SESSION_DOMAIN": ".triglavianconsortium.com",
}
seen = set()
out = []
for line in lines:
    key = line.split("=", 1)[0] if "=" in line and not line.lstrip().startswith("#") else None
    if key in updates:
        out.append(f"{key}={updates[key]}")
        seen.add(key)
    else:
        out.append(line)
for key, value in updates.items():
    if key not in seen:
        out.append(f"{key}={value}")
path.write_text("\n".join(out) + "\n")
PY

cp -a "$REPO/custom/seat-web/." "$SEAT_DIR/packages/eveseat/web/"
rm -f "$SEAT_DIR/packages/eveseat/web/src/resources/views/reactions/ship-tree.blade.php"
mkdir -p "$SEAT_DIR/packages/assetmgr" "$SEAT_DIR/packages/seat-ship-production"
cp -a "$REPO/custom/assetmgr/." "$SEAT_DIR/packages/assetmgr/"
cp -a "$REPO/custom/seat-ship-production/." "$SEAT_DIR/packages/seat-ship-production/"
install -m 0644 "$REPO/seat-docker-override.json" "$SEAT_DIR/packages/override.json"

compose config --quiet
compose pull
compose up -d

# The SeAT image loads eveseat/web from /var/www/seat/vendor/eveseat/web.
# packages/eveseat/web is the persistent custom overlay, so copy its contents
# into each running SeAT container after startup (without deleting upstream files).
for container in rigauth-front-1 rigauth-worker-1 rigauth-scheduler-1; do
  docker inspect "$container" >/dev/null 2>&1 || {
    echo "STOP: expected SeAT container $container was not created."; exit 1;
  }
  docker cp "$SEAT_DIR/packages/eveseat/web/." "$container:/var/www/seat/vendor/eveseat/web/"
done

echo "Removing the unsupported EVE SSO scope from SeAT profiles."
attempt=0
fixed=0
while (( attempt < 90 )); do
  attempt=$((attempt + 1))
  if docker exec rigauth-front-1 php artisan tinker --execute='$profiles=collect(setting("sso_scopes",true)); $removed=0; $profiles->each(function($p) use (&$removed){$before=count($p->scopes); $p->scopes=array_values(array_filter($p->scopes,fn($s)=>$s!=="esi-corporations.read_projects.v1")); $removed += $before-count($p->scopes);}); setting(["sso_scopes",$profiles],true); echo "Removed ".$removed." unsupported scope occurrence(s).".PHP_EOL;' ; then
    fixed=1
    break
  fi
  sleep 5
done
[[ "$fixed" -eq 1 ]] || { echo "STOP: SeAT SSO scopes could not be updated after startup."; exit 1; }

echo "SeAT containers launched with official image ghcr.io/eveseat/seat:5.0.110."
echo "Public app: https://triglavianconsortium.com"
echo "EVE SSO callback remains https://auth.triglavianconsortium.com/auth/eve/callback."
echo "Backup retained at $BACKUP"
