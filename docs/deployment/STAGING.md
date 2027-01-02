# StageaStuff staging environment (coolploy)

Staging is a second, isolated Compose project on **coolploy** (`10.30.0.140`).
It mirrors production (`stageastuff.com`) but uses its own directory, env file,
volumes, host port, and hostnames:

| Item | Staging |
| :--- | :--- |
| Deployment directory | `/opt/stagea-staging` |
| Compose project | `stagea-staging` |
| Env file (0600) | `/opt/stagea-staging/infra/.env` (also vaulted in Vaultwarden) |
| Host port | `0.0.0.0:5315` (production Caddy stays on `5314`) |
| Access | Tailnet only (DNS-only A -> `100.64.0.64`, Caddy CT HTTPS, no Cloudflare Tunnel); production is public via Tunnel |
| Hostnames | `staging.stageastuff.com`, `staging-{forum,wiki,blog,shop,auth,parts}.stageastuff.com` |
| Shell image | `stagea-shell:staging` (built with `PUBLIC_SITE_URL=https://staging.stageastuff.com`) |
| Shop image | `stagea-shop:staging` (built with `NEXT_PUBLIC_STOREFRONT_URL=https://staging-shop.stageastuff.com`) |

The staging overlay is `infra/compose.staging.yaml` + `infra/Caddyfile.staging`;
the wrapper is `infra/deploy-staging.sh`.

## Branch workflow

The staging checkout at `/opt/stagea-staging` tracks the `staging` branch
(not `main`; `main` is production and deploys only via the main-branch CI
workflow). Cut feature branches from `main`, merge them to `staging` to test
them, and promote `staging` back to `main` when they are ready for production.

## Deploy

From `/opt/stagea-staging`:

```sh
# Normal day-2 start/recreate (no rebuilds):
./infra/deploy-staging.sh

# Fetch the tracked branch, fast-forward it, and redeploy (rebuilds when asked):
STAGEA_PULL=1 ./infra/deploy-staging.sh

# Rebuild the repo-built images before starting:
STAGEA_PULL=1 STAGEA_BUILD_SHELL=1 STAGEA_BUILD_SHOP=1 ./infra/deploy-staging.sh

# Rebuild just the shell after a shell change:
STAGEA_PULL=1 STAGEA_BUILD_SHELL=1 ./infra/deploy-staging.sh shell
```

With `STAGEA_PULL=1`, if `infra/Caddyfile.staging` changed between the old and
new HEAD, the wrapper force-recreates the Caddy container so it picks up the
new bind-mounted file (a reload alone can keep the old inode). A dirty working
tree or a diverged branch makes `git merge --ff-only` stop before anything is
rebuilt.

### Auto-deploy from the staging branch

The coolploy host runs `stagea-staging-autodeploy.timer` (every minute). It
fetches origin `staging`; if the commit moved, it rebuilds the shell when
`shell/` changed and the shop when `shop/` or `infra/shop.Dockerfile`
changed, then runs the same `STAGEA_PULL=1` deploy path. A failed deploy is
retried on the next tick until it succeeds. The last successfully deployed
commit is recorded in `.git/stagea-staging-last-deploy`.

Install/check on coolploy:

```sh
cp infra/systemd/stagea-staging-autodeploy.service /etc/systemd/system/
cp infra/systemd/stagea-staging-autodeploy.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now stagea-staging-autodeploy.timer
systemctl list-timers stagea-staging-autodeploy.timer
journalctl -u stagea-staging-autodeploy.service -n 50
```

Staging is a host-native Compose project on coolploy (not a Coolify-panel
application). The production host (R320 / `coolify-r32x`) is untouched.

Start services selectively when needed, for example:

```sh
./infra/deploy-staging.sh --wait auth
```

The shop build expects the `shop/` source tree at `/opt/stagea-staging/shop`.
Staging is a real git checkout of the `staging` branch with the pinned `shop`
submodule initialized (the production host does not check out that submodule).
Staging uses its own Saleor channel `stageastuff-staging` on the shared external
Saleor instance (`https://shop.heff.industries/graphql/`). Products, variants,
prices, collections, and shipping methods were cloned from the production
`stageastuff` channel, and the staging channel uses the same
`TRANSACTION_FLOW` mark-as-paid strategy so Stripe transactions initialize.
Staging `.env` sets `NEXT_PUBLIC_DEFAULT_CHANNEL=stageastuff-staging` and
`NEXT_PUBLIC_ENABLE_STRIPE_PAYMENTS=true`; the Stripe Saleor app maps this
channel to the existing test-mode Stripe config and the active test connected
account. Staging checkouts are therefore Stripe test-mode and land in the
staging channel, not production `stageastuff`. The Saleor database itself is
still shared, so staging orders are real Saleor records in the staging
channel; a fully separate Saleor instance remains future work. The `staging`
branch tracks the current `main` commit when nothing is being tested on
staging.

## First run and data

Staging starts with fresh named volumes (`stagea-staging_*`). Keycloak imports
the staging realm file (`infra/realm-stagea-staging.json`, generated from the
production realm with the staging redirect URIs) and Directus bootstraps its
admin from `.env`. First-run initialization was completed for both production
and staging on 2027-01-01: NodeBB admin (guest search enabled), MediaWiki
installer + persisted `LocalSettings.php`, Ghost owner + Content API key,
Keycloak realm admin/group role mappings + confidential client secrets, and
Directus `parts` collection + `Catalog Reader` policy/role + read-only API
token (`shell@stageastuff.com`).

- **Stagea production env (coolploy 10.30.0.140)** / **Stagea staging env
  (coolploy 10.30.0.140)** — complete `.env` files (authoritative config).
- **Stagea sub-app admin credentials — production (coolploy 10.30.0.140)** /
  **Stagea sub-app admin credentials — staging (coolploy 10.30.0.140)** —
  NodeBB, MediaWiki, Ghost, Keycloak, Directus credentials and the confidential
  `forum-client`/`wiki-client`/`blog-client`/`shop-client`/`parts-client`
  secrets.

## DNS and tailnet-only access

All seven staging `stageastuff.com` records are DNS-only `A` records pointing
at Caddy CT's tailnet address `100.64.0.64`; the main Cloudflare Tunnel does
not route staging hostnames. Production (`stageastuff.com`, `www`, `app`,
`forum`, `wiki`, `blog`, `shop`, `auth`, `parts`) is public again via proxied
tunnel CNAMEs and the nine production ingress rules on the main tunnel.
Caddy CT terminates Let's Encrypt TLS (`*.stageastuff.com`) and reverse-proxies
the seven staging hostnames to `http://10.30.0.140:5315` (production stays on
`:5314`). Requests whose source is not tailnet/loopback (including Cloudflare
Tunnel connectors) receive `403 StageaStuff is tailnet only`. See
[TAILNET_ACCESS.md](./TAILNET_ACCESS.md) for the full architecture, Caddy edge
block, verification, and rollback.

## Health check

Use `https://staging.stageastuff.com/healthz` from the tailnet (expects 200).
The origin also answers a hostless `GET http://10.30.0.140:5315/healthz`
from the Caddy CT, loopback, coolploy itself, and the Kuma host
(`10.30.0.87`), so Uptime Kuma monitor #94 can keep probing the LAN origin
directly. Other services do not expose `/healthz` at the edge (their
container healthchecks are internal).

## Feature development sandbox

- **Branch/deploy loop:** push to `staging`; coolploy auto-deploys within a
  minute (shell rebuilt on `shell/` changes, shop rebuilt on `shop/` or
  `infra/shop.Dockerfile` changes). Production/R320 is untouched.
- **Commerce:** isolated `stageastuff-staging` Saleor channel and Stripe test
  mode are wired; staging storefront is
  `https://staging-shop.stageastuff.com`.
- **Admin surfaces:** `staging-auth` (Keycloak), `staging-parts` (Directus),
  `staging-forum`, `staging-wiki` (`/index.php`), `staging-blog` (`/ghost/`),
  and `staging-shop` are tailnet-only via Caddy CT; credentials are in the
  staging Vaultwarden item and `/root/stagea-subapp-admins.json` on coolploy
  (`staging` section).
- **Alerting/observability:** Kuma monitor #94 probes the staging origin
  `/healthz`; homelab ntfy, Kuma, Grafana, Prometheus, and Loki remain
  available. Staging containers currently log to Docker json-file only; add a
  log shipper to this staging overlay when telemetry work starts.
- **New feature areas (advertising, analytics/telemetry, cross-app admin,
  security flows, events):** add supporting services to
  `infra/compose.staging.yaml` and `infra/Caddyfile.staging` on the `staging`
  branch first; keep production `main`/R320 unchanged until promoted.

## Shell config note

`shell/` service URLs (`FORUM_URL`, `WIKI_URL`, `BLOG_URL`) are runtime server
env values (`access: "secret"` in `shell/astro.config.mjs`), so the same shell
image works in staging and production without baking localhost links into the
build. The canonical origin comes from the build-time `PUBLIC_SITE_URL` arg
(default `https://stageastuff.com`; staging override sets the staging origin).
