#!/usr/bin/env bash
set -Eeuo pipefail
REPO=/opt/rigauth
cd "$REPO"
[[ "$EUID" -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }
[[ -d .git ]] || { echo "Rigauth checkout not found at $REPO." >&2; exit 1; }
[[ "$(git remote get-url origin)" == "https://github.com/bfkerfien/rigauth.git" ]] || { echo "Unexpected repository origin." >&2; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { git status --short; echo "Working tree is not clean; refusing deployment." >&2; exit 1; }
git fetch --no-tags origin main
git switch main
git pull --ff-only origin main
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || { echo "Local main is not synchronized with origin/main." >&2; exit 1; }
if [[ ! -f .env ]]; then
  cp .env.example .env
  chmod 600 .env
  echo "Created .env. Set APP_URL, RIGAUTH_DOMAIN, database passwords and EVE SSO credentials, then run this script again." >&2
  exit 2
fi
grep -q '^APP_KEY=base64:[^[:space:]]' .env || {
  KEY="$(openssl rand -base64 32 | tr -d '\n')"
  sed -i "s|^APP_KEY=.*|APP_KEY=base64:$KEY|" .env
  grep -q '^APP_KEY=' .env || printf '\nAPP_KEY=base64:%s\n' "$KEY" >> .env
  chmod 600 .env
}
docker compose -p rigauth-core config --quiet
docker compose -p rigauth-core build app
docker compose -p rigauth-core up -d
docker compose -p rigauth-core exec -T app php artisan migrate --force
docker compose -p rigauth-core exec -T app php artisan optimize
PORT="$(sed -n 's/^RIGAUTH_HTTP_PORT=//p' .env | tail -n1)"
PORT="${PORT:-8080}"
python3 - "$PORT" <<'PY'
import sys,time,urllib.request
url=f"http://127.0.0.1:{sys.argv[1]}/up"
for _ in range(30):
    try:
        with urllib.request.urlopen(url,timeout=3) as response:
            if response.status == 200:
                print("Rigauth core health check passed.")
                break
    except Exception:
        time.sleep(2)
else:
    raise SystemExit("Rigauth core health check failed; inspect: docker compose -p rigauth-core logs --tail=100")
PY
echo "Rigauth core deployment completed. Existing feature source directories were not modified."
