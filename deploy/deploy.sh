#!/usr/bin/env bash
# Run FROM YOUR TERMINAL after 01-create-ec2.sh. Packs the app, uploads it, switches the release,
# waits for the health check and rolls back automatically if it fails.
# Usage:  ./deploy/deploy.sh                       (HTTP on the Elastic IP)
#         DOMAIN=ir.example.com ./deploy/deploy.sh (HTTPS with automatic certificate)
set -euo pipefail
cd "$(dirname "$0")"; DEPLOY_DIR="$PWD"; cd ..
[ -f "$DEPLOY_DIR/.state" ] || { echo "Run deploy/01-create-ec2.sh first"; exit 1; }
# shellcheck disable=SC1091
. "$DEPLOY_DIR/.state"
SITE_ADDRESS="${DOMAIN:-:80}"
SSH_OPTS=(-i "$KEY" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10)
R="ubuntu@$IP"; REL="$(date +%Y%m%d%H%M%S)"; TGZ="/tmp/ir-$REL.tgz"

echo ">> Waiting for server bootstrap (first run takes ~2 min)"
for i in $(seq 1 30); do ssh "${SSH_OPTS[@]}" "$R" 'test -f /var/log/ir-bootstrap.done' 2>/dev/null && break; sleep 10; done
ssh "${SSH_OPTS[@]}" "$R" 'test -f /var/log/ir-bootstrap.done' || { echo "!! Server not ready; check: ssh -i $KEY $R 'sudo tail -50 /var/log/cloud-init-output.log'"; exit 1; }

echo ">> Packing release $REL (no .env, .git, deploy, aws-deploy-kit)"
COPYFILE_DISABLE=1 tar -czf "$TGZ" --exclude='./.git' --exclude='./.env*' --exclude='./deploy' \
  --exclude='./aws-deploy-kit' --exclude='.DS_Store' .
scp "${SSH_OPTS[@]}" "$TGZ" "$DEPLOY_DIR/compose.yml" "$DEPLOY_DIR/Caddyfile" "$R:/tmp/"
rm -f "$TGZ"

echo ">> Switching release on the server"
ssh "${SSH_OPTS[@]}" "$R" REL="$REL" SITE_ADDRESS="$SITE_ADDRESS" bash -s <<'REMOTE'
set -euo pipefail
cd /opt/ir-module
mkdir -p "releases/$REL" && tar -xzf "/tmp/ir-$REL.tgz" -C "releases/$REL" && rm -f "/tmp/ir-$REL.tgz"
mv /tmp/compose.yml /tmp/Caddyfile .
echo "SITE_ADDRESS=$SITE_ADDRESS" > .env
PREV="$(readlink -f current 2>/dev/null || true)"
ln -sfn "/opt/ir-module/releases/$REL" current
docker compose up -d --force-recreate
ok=0
for _ in $(seq 1 30); do
  s="$(docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q web)" 2>/dev/null || echo none)"
  [ "$s" = healthy ] && { ok=1; break; }; sleep 3
done
if [ "$ok" != 1 ]; then
  echo "!! Unhealthy - rolling back"; docker compose logs --tail=40 web || true
  if [ -n "$PREV" ] && [ -d "$PREV" ]; then ln -sfn "$PREV" current; docker compose up -d --force-recreate; echo "Rolled back to $PREV"; fi
  exit 1
fi
ls -1dt releases/* | tail -n +6 | xargs -r rm -rf   # keep the last 5 releases
echo "Release $REL is live"
REMOTE

if [ "$SITE_ADDRESS" = ":80" ]; then echo "Open: http://$IP/"; else echo "Open: https://$SITE_ADDRESS/  (DNS A record must point to $IP)"; fi
