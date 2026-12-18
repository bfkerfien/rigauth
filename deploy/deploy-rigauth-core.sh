#!/usr/bin/env bash
set -Eeuo pipefail
REPO=/opt/rigauth
PROJECT=rigauth-core
cd "$REPO"
# Ignore stale Compose overrides from the previous deployment environment.
unset COMPOSE_FILE COMPOSE_PATH_SEPARATOR
compose() { docker compose --env-file "$REPO/.env" -f "$REPO/docker-compose.yml" -p "$PROJECT" "$@"; }
DEPLOY_STARTED=0
DEPLOY_SUCCEEDED=0
rollback_on_failure() {
  status=$?
  if [[ -n "${LEGACY_EXPORT:-}" ]]; then rm -f "$LEGACY_EXPORT"; fi
  if [[ "$DEPLOY_STARTED" -eq 1 && "$DEPLOY_SUCCEEDED" -ne 1 ]]; then
    compose stop web worker scheduler app >/dev/null 2>&1 || true
  fi
  return "$status"
}
trap rollback_on_failure EXIT
fail() { echo "ERROR: $*" >&2; exit 1; }
env_value() { awk -F= -v key="$1" '$1 == key {sub(/^[^=]*=/, ""); value=$0} END {print value}' .env; }
[[ "$EUID" -eq 0 ]] || fail "Run with sudo."
[[ -d .git ]] || fail "Rigauth checkout not found at $REPO."
[[ "$(git remote get-url origin)" == "https://github.com/bfkerfien/rigauth.git" ]] || fail "Unexpected repository origin."
[[ -z "$(git status --porcelain)" ]] || { git status --short; fail "Working tree is not clean; refusing deployment."; }
git fetch --no-tags origin main
git switch main
git pull --ff-only origin main
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "Local main is not synchronized with origin/main."
# Recover established production settings from the existing server stack when the
# new core .env is missing or was previously initialized from the blank example.
LEGACY_ENV="/opt/seat-docker/.env"
LEGACY_FRONT="${RIGAUTH_LEGACY_FRONT_CONTAINER:-}"
if [[ -z "$LEGACY_FRONT" ]]; then
  LEGACY_FRONT="$(docker ps --format '{{.Names}} {{.Label "com.docker.compose.service"}}' | awk '$2 == "front" {print $1; exit}')"
fi
LEGACY_EXPORT="$(mktemp)"
if [[ -n "$LEGACY_FRONT" ]] && docker inspect "$LEGACY_FRONT" >/dev/null 2>&1; then
  docker exec "$LEGACY_FRONT" printenv > "$LEGACY_EXPORT" 2>/dev/null || : 
fi
python3 - "$REPO/.env" "$REPO/.env.example" "$LEGACY_ENV" "$LEGACY_EXPORT" <<'PY'
import os, re, sys, tempfile
target, example, legacy_file, container_file = sys.argv[1:]
def read_env(path):
    data = {}
    try:
        lines = open(path, encoding="utf-8").read().splitlines()
    except FileNotFoundError:
        return data
    for line in lines:
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
            line = line[7:]
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\\"":
            value = value[1:-1]
        data[key.strip()] = value
    return data
defaults = read_env(example)
current = read_env(target)
legacy = read_env(legacy_file)
container = read_env(container_file)
# Existing non-placeholder values always win. Otherwise recover from the live
# application container first, then the previous stack's protected .env.
aliases = {
    "APP_KEY": ("APP_KEY",),
    "DB_DATABASE": ("DB_DATABASE", "MARIADB_DATABASE", "MYSQL_DATABASE"),
    "DB_USERNAME": ("DB_USERNAME", "MARIADB_USER", "MYSQL_USER"),
    "DB_PASSWORD": ("DB_PASSWORD", "MARIADB_PASSWORD", "MYSQL_PASSWORD"),
    "DB_ROOT_PASSWORD": ("DB_ROOT_PASSWORD", "MARIADB_ROOT_PASSWORD", "MYSQL_ROOT_PASSWORD"),
    "EVE_SSO_CLIENT_ID": ("EVE_SSO_CLIENT_ID", "EVE_CLIENT_ID"),
    "EVE_SSO_CLIENT_SECRET": ("EVE_SSO_CLIENT_SECRET", "EVE_CLIENT_SECRET"),
}
merged = dict(defaults)
merged.update(current)
for key, names in aliases.items():
    value = merged.get(key, "")
    if not value or value in ("null", "change-me", "your-secret-here"):
        value = next((source[name] for source in (container, legacy) for name in names if source.get(name)), "")
        if value:
            merged[key] = value
# Carry forward the established app encryption key if it exists; never invent
# a replacement when a recoverable production key is available.
for key in ("APP_URL", "RIGAUTH_DOMAIN", "RIGAUTH_ROOT_DOMAIN", "EVE_SSO_REDIRECT_URI"):
    if not current.get(key):
        merged[key] = defaults.get(key, "")
if not merged.get("APP_KEY") and not current.get("APP_KEY"):
    merged["APP_KEY"] = ""
directory = os.path.dirname(target)
fd, temp = tempfile.mkstemp(prefix=".env.", dir=directory, text=True)
with os.fdopen(fd, "w", encoding="utf-8") as out:
    for key, value in merged.items():
        out.write(f"{key}={value}\n")
os.chmod(temp, 0o600)
os.replace(temp, target)
PY
chmod 0600 .env
[[ -n "$(env_value DB_PASSWORD)" ]] || fail "Could not recover DB_PASSWORD from the existing stack; existing production settings were preserved."
[[ -n "$(env_value EVE_SSO_CLIENT_ID)" ]] || fail "Could not recover EVE SSO client ID from the existing stack; existing production settings were preserved."
[[ -n "$(env_value EVE_SSO_CLIENT_SECRET)" ]] || fail "Could not recover EVE SSO client secret from the existing stack; existing production settings were preserved."
if ! grep -Eq '^APP_KEY=base64:[A-Za-z0-9+/]{43}=
for key in APP_URL RIGAUTH_DOMAIN RIGAUTH_ROOT_DOMAIN DB_DATABASE DB_USERNAME DB_PASSWORD DB_ROOT_PASSWORD EVE_SSO_CLIENT_ID EVE_SSO_CLIENT_SECRET EVE_SSO_REDIRECT_URI; do
  value="$(env_value "$key")"
  [[ -n "$value" ]] || fail "$key is empty in .env."
  [[ "$value" != *"example.com"* ]] || fail "$key still contains the example domain."
done
[[ "$(env_value APP_DEBUG)" == "false" ]] || fail "APP_DEBUG must be false in production."
[[ "$(env_value APP_ENV)" == "production" ]] || fail "APP_ENV must be production."
[[ "$(env_value REDIS_CLIENT)" == "phpredis" ]] || fail "REDIS_CLIENT must be phpredis."
DOMAIN="$(env_value RIGAUTH_DOMAIN)"
[[ "$(env_value APP_URL)" == "https://$DOMAIN" ]] || fail "APP_URL must be https://$DOMAIN."
[[ "$(env_value EVE_SSO_REDIRECT_URI)" == "https://$DOMAIN/auth/eve/callback" ]] || fail "EVE_SSO_REDIRECT_URI must match the public callback URL."
TRAEFIK_NETWORK="$(env_value RIGAUTH_TRAEFIK_NETWORK)"
TRAEFIK_NETWORK="${TRAEFIK_NETWORK:-traefik}"
docker network inspect "$TRAEFIK_NETWORK" >/dev/null 2>&1 || fail "Docker proxy network '$TRAEFIK_NETWORK' does not exist."
compose config --quiet
compose build --pull app
DEPLOY_STARTED=1
compose up -d
compose exec -T app php artisan migrate --force
compose exec -T app php artisan optimize
for attempt in $(seq 1 30); do
  if compose exec -T web sh -lc 'wget -q -O /dev/null http://127.0.0.1:8080/up'; then
    echo "Rigauth core health check passed."
    DEPLOY_SUCCEEDED=1
    exit 0
  fi
  sleep 2
done
compose ps >&2
compose logs --tail=100 >&2
fail "Rigauth core health check failed."
 .env; then
  fail "APP_KEY could not be recovered from the existing production application; refusing to generate a replacement encryption key."
fi
for key in APP_URL RIGAUTH_DOMAIN RIGAUTH_ROOT_DOMAIN DB_DATABASE DB_USERNAME DB_PASSWORD DB_ROOT_PASSWORD EVE_SSO_CLIENT_ID EVE_SSO_CLIENT_SECRET EVE_SSO_REDIRECT_URI; do
  value="$(env_value "$key")"
  [[ -n "$value" ]] || fail "$key is empty in .env."
  [[ "$value" != *"example.com"* ]] || fail "$key still contains the example domain."
done
[[ "$(env_value APP_DEBUG)" == "false" ]] || fail "APP_DEBUG must be false in production."
[[ "$(env_value APP_ENV)" == "production" ]] || fail "APP_ENV must be production."
[[ "$(env_value REDIS_CLIENT)" == "phpredis" ]] || fail "REDIS_CLIENT must be phpredis."
DOMAIN="$(env_value RIGAUTH_DOMAIN)"
[[ "$(env_value APP_URL)" == "https://$DOMAIN" ]] || fail "APP_URL must be https://$DOMAIN."
[[ "$(env_value EVE_SSO_REDIRECT_URI)" == "https://$DOMAIN/auth/eve/callback" ]] || fail "EVE_SSO_REDIRECT_URI must match the public callback URL."
TRAEFIK_NETWORK="$(env_value RIGAUTH_TRAEFIK_NETWORK)"
TRAEFIK_NETWORK="${TRAEFIK_NETWORK:-traefik}"
docker network inspect "$TRAEFIK_NETWORK" >/dev/null 2>&1 || fail "Docker proxy network '$TRAEFIK_NETWORK' does not exist."
compose config --quiet
compose build --pull app
DEPLOY_STARTED=1
compose up -d
compose exec -T app php artisan migrate --force
compose exec -T app php artisan optimize
for attempt in $(seq 1 30); do
  if compose exec -T web sh -lc 'wget -q -O /dev/null http://127.0.0.1:8080/up'; then
    echo "Rigauth core health check passed."
    DEPLOY_SUCCEEDED=1
    exit 0
  fi
  sleep 2
done
compose ps >&2
compose logs --tail=100 >&2
fail "Rigauth core health check failed."
