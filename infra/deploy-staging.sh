#!/bin/sh
# Day-2 deploy wrapper for the isolated Stagea staging stack on coolploy.
# Staging listens on host 0.0.0.0:5315 behind Caddy CT (tailnet-only); production
# lives in a separate Compose project (`stagea`) and keeps port 5314.
# Build images only when asked:
#   STAGEA_BUILD_SHELL=1 STAGEA_BUILD_SHOP=1 ./infra/deploy-staging.sh
# Otherwise this just runs `compose up -d` with any passed arguments.
# Set STAGEA_PULL=1 to fast-forward the current git branch from origin first;
# if infra/Caddyfile.staging changed, Caddy is force-recreated because the
# bind-mounted file is replaced by a new inode.
set -eu
cd "$(dirname "$0")/.."
compose() {
  docker compose \
    -p stagea-staging \
    -f infra/compose.yaml \
    -f infra/compose.staging.yaml \
    --env-file infra/.env "$@"
}
if [ "${STAGEA_PULL:-0}" = "1" ]; then
  before=$(git rev-parse HEAD)
  branch=$(git symbolic-ref --short -q HEAD || true)
  if [ -z "$branch" ]; then
    echo "staging checkout is detached; checkout a branch before STAGEA_PULL=1" >&2
    exit 1
  fi
  git fetch origin "$branch"
  git merge --ff-only FETCH_HEAD
  after=$(git rev-parse HEAD)
  if [ "$before" != "$after" ] && ! git diff --quiet "$before" "$after" -- infra/Caddyfile.staging; then
    compose up -d --no-deps --force-recreate caddy
  fi
fi
if [ "${STAGEA_BUILD_SHELL:-0}" = "1" ]; then
  compose build shell
fi
if [ "${STAGEA_BUILD_SHOP:-0}" = "1" ]; then
  compose build shop
fi
compose up -d "$@"
