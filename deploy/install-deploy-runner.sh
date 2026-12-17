#!/usr/bin/env bash
set -Eeuo pipefail

REPO="/opt/rigauth"
SEAT_DIR="/opt/seat-docker"
FRONT_CONTAINER="${SEAT_FRONT_CONTAINER:-}"
SERVICE_FILE="/etc/systemd/system/rigauth-deploy-runner.service"
ENV_FILE="/etc/rigauth-deployer.env"

[[ $EUID -eq 0 ]] || { echo "Run this installer with sudo."; exit 1; }
[[ -d "$REPO/.git" ]] || { echo "Missing Git checkout at $REPO."; exit 1; }
[[ -f "$REPO/deploy/rigauth-deploy-runner.py" ]] || { echo "Missing deployment runner source."; exit 1; }
if [[ -z "$FRONT_CONTAINER" ]]; then
  # Discover the live SeAT Laravel container without assuming Compose names.
  while IFS= read -r candidate; do
    [[ -n "$candidate" ]] || continue
    if docker exec "$candidate" sh -lc 'test -f artisan && php artisan --version >/dev/null 2>&1' >/dev/null 2>&1; then
      FRONT_CONTAINER="$candidate"
      break
    fi
  done < <(docker ps -q)
fi
[[ -n "$FRONT_CONTAINER" ]] || {
  echo "Could not identify a running SeAT Laravel container."
  echo "No runner configuration was changed. Set SEAT_FRONT_CONTAINER to the correct running container ID/name and rerun."
  exit 1
}
docker inspect "$FRONT_CONTAINER" >/dev/null 2>&1 || { echo "Could not inspect SeAT front container: $FRONT_CONTAINER"; exit 1; }

GATEWAY="$(docker inspect "$FRONT_CONTAINER" | python3 -c 'import json,sys; d=json.load(sys.stdin)[0]; n=d.get("NetworkSettings",{}).get("Networks",{}); print(next((v.get("Gateway","") for v in n.values() if v.get("Gateway")), ""))')"
[[ -n "$GATEWAY" ]] || { echo "Could not determine the SeAT container network gateway."; exit 1; }
APP_DIR="$(docker exec "$FRONT_CONTAINER" pwd)"
[[ -n "$APP_DIR" ]] || { echo "Could not determine SeAT application directory."; exit 1; }
docker exec "$FRONT_CONTAINER" test -f "$APP_DIR/.env" || { echo "Could not find Laravel .env at $APP_DIR/.env inside $FRONT_CONTAINER."; exit 1; }

if [[ -f "$ENV_FILE" ]]; then
  SECRET="$(sed -n 's/^RIGAUTH_DEPLOY_SECRET=//p' "$ENV_FILE" | tail -n1)"
else
  SECRET=""
fi
if [[ -z "$SECRET" ]]; then
  SECRET="$(openssl rand -hex 32)"
fi

install -d -m 0750 /var/lib/rigauth-deployer /var/log/rigauth-deploy
chmod 0750 /var/lib/rigauth-deployer /var/log/rigauth-deploy
cat > "$ENV_FILE" <<EOF
RIGAUTH_DEPLOY_BIND=$GATEWAY
RIGAUTH_DEPLOY_PORT=8765
RIGAUTH_DEPLOY_SECRET=$SECRET
RIGAUTH_REPO=$REPO
EOF
chmod 0600 "$ENV_FILE"

install -m 0644 "$REPO/deploy/rigauth-deploy-runner.service" "$SERVICE_FILE"

# Configure the Laravel container's application environment without exposing the key in command output.
docker exec "$FRONT_CONTAINER" sh -lc "grep -v '^RIGAUTH_DEPLOY_API_URL=' '$APP_DIR/.env' | grep -v '^RIGAUTH_DEPLOY_SECRET=' > '$APP_DIR/.env.rigauth.tmp' && printf '\nRIGAUTH_DEPLOY_API_URL=http://$GATEWAY:8765\nRIGAUTH_DEPLOY_SECRET=$SECRET\n' >> '$APP_DIR/.env.rigauth.tmp' && mv '$APP_DIR/.env.rigauth.tmp' '$APP_DIR/.env'"
systemctl daemon-reload
systemctl enable --now rigauth-deploy-runner.service
systemctl restart rigauth-deploy-runner.service
docker exec "$FRONT_CONTAINER" php artisan config:clear
docker restart "$FRONT_CONTAINER"

echo "Restricted deployment runner installed."
echo "Runner listens only on the SeAT Docker network gateway: $GATEWAY:8765"
echo "The web control is limited in the application to linked characters Ipowimo or Turaneau."
