#!/usr/bin/env bash
# Runs ON the EC2 instance as root (sent by GitHub Actions through SSM Run Command).
# Usage: release.sh <source-repo-https-url> <ref> <domain-or-empty>     (env FORCE=1 to redeploy the same commit)
# Flow: fetch published repo -> new release dir -> switch symlink -> recreate container -> health check -> rollback on failure.
set -euo pipefail
REPO="${1:?repo url}"; REF="${2:-main}"; DOMAIN="${3:-}"; FORCE="${FORCE:-0}"
[[ "$REPO" =~ ^https://github\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+(\.git)?$ ]] || { echo "bad repo url"; exit 2; }
[[ "$REF" =~ ^[A-Za-z0-9._/-]+$ ]] || { echo "bad ref"; exit 2; }
[[ -z "$DOMAIN" || "$DOMAIN" =~ ^[A-Za-z0-9.-]+$ ]] || { echo "bad domain"; exit 2; }
SITE_ADDRESS="${DOMAIN:-:80}"

BASE=/opt/ir-module; CTL="$BASE/ctl"; export HOME=/root
command -v git >/dev/null || { apt-get update -y && apt-get install -y git; }
cd "$BASE"; mkdir -p releases

[ -d src.git ] || git init --bare -q src.git
git -C src.git fetch -q --depth 1 "$REPO" "$REF"
SHA="$(git -C src.git rev-parse FETCH_HEAD)"
echo "Source $REPO@$REF = $SHA"

running() { docker compose ps -q web 2>/dev/null | grep -q .; }
if [ "$FORCE" != 1 ] && [ "$(cat .deployed_sha 2>/dev/null || true)" = "$SHA" ] \
   && [ "$(cat .deployed_site 2>/dev/null || true)" = "$SITE_ADDRESS" ] && running; then
  echo "Already up to date ($SHA). Nothing to do."; exit 0
fi

REL="$(date +%Y%m%d%H%M%S)-${SHA:0:7}"; DIR="$BASE/releases/$REL"
mkdir -p "$DIR"; git -C src.git archive "$SHA" | tar -x -C "$DIR"
[ -f "$DIR/index.html" ] || { echo "index.html missing in $SHA - refusing to deploy"; rm -rf "$DIR"; exit 1; }
rm -rf "$DIR/deploy" "$DIR/.github" "$DIR/aws-deploy-kit"   # never serve deploy files publicly

cp "$CTL/compose.yml" "$CTL/Caddyfile" "$BASE/"
echo "SITE_ADDRESS=$SITE_ADDRESS" > "$BASE/.env"
PREV="$(readlink -f current 2>/dev/null || true)"
ln -sfn "$DIR" current
docker compose up -d --force-recreate

ok=0
for _ in $(seq 1 30); do
  s="$(docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q web)" 2>/dev/null || echo none)"
  [ "$s" = healthy ] && { ok=1; break; }; sleep 3
done
if [ "$ok" != 1 ]; then
  echo "!! Unhealthy - rolling back"; docker compose logs --tail=40 web || true
  if [ -n "$PREV" ] && [ -d "$PREV" ]; then ln -sfn "$PREV" current; docker compose up -d --force-recreate; echo "Rolled back to $PREV"; fi
  rm -rf "$DIR"; exit 1
fi
echo "$SHA" > .deployed_sha; echo "$SITE_ADDRESS" > .deployed_site
ls -1dt releases/* | tail -n +6 | xargs -r rm -rf
echo "Release $REL live ($SHA)"
