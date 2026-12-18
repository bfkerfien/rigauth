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
if [[ ! -f .env ]]; then
  install -m 0600 .env.example .env
  echo "Created /opt/rigauth/.env. Configure the required production values, then run this script again."
  exit 2
fi
chmod 0600 .env
if ! grep -Eq '^APP_KEY=base64:[A-Za-z0-9+/]{43}=$' .env; then
  KEY="$(openssl rand -base64 32 | tr -d '\n')"
  if grep -q '^APP_KEY=' .env; then sed -i "s|^APP_KEY=.*|APP_KEY=base64:$KEY|" .env; else printf '\nAPP_KEY=base64:%s\n' "$KEY" >> .env; fi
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
