#!/bin/sh
# coolploy day-2 deploy wrapper for Stagea.
# Host :80/:443 belong to Dokploy Traefik, so infra/compose.coolploy.yaml moves
# Caddy to internal HTTP-only :5314 reached by the Cloudflare Tunnel connector.
# Shell is built locally (stagea-shell:local); change SHELL_IMAGE in infra/.env
# to a pullable GHCR tag once that package is public.
# Shop is pulled via SHOP_IMAGE (for example stagea-shop:local) because
# production hosts do not check out the shop/ submodule; set SHOP_IMAGE in
# infra/.env to the built/published tag.
set -eu
cd "$(dirname "$0")/.."
compose() {
  docker compose \
    -f infra/compose.yaml \
    -f infra/compose.coolploy.yaml \
    --env-file infra/.env "$@"
}
if [ "${STAGEA_BUILD_SHELL:-1}" = "1" ]; then
  compose build shell
fi
exec compose up -d "$@"
