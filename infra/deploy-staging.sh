#!/bin/sh
# Day-2 deploy wrapper for the isolated Stagea staging stack on coolploy.
# Staging listens on host 0.0.0.0:5315 behind Caddy CT (tailnet-only); production
# lives in a separate Compose project (`stagea`) and keeps port 5314.
# Build images only when asked:
#   STAGEA_BUILD_SHELL=1 STAGEA_BUILD_SHOP=1 ./infra/deploy-staging.sh
# Otherwise this just runs `compose up -d` with any passed arguments.
set -eu
cd "$(dirname "$0")/.."
compose() {
  docker compose \
    -p stagea-staging \
    -f infra/compose.yaml \
    -f infra/compose.staging.yaml \
    --env-file infra/.env "$@"
}
if [ "${STAGEA_BUILD_SHELL:-0}" = "1" ]; then
  compose build shell
fi
if [ "${STAGEA_BUILD_SHOP:-0}" = "1" ]; then
  compose build shop
fi
compose up -d "$@"
