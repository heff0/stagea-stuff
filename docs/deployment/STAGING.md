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

## Deploy

From `/opt/stagea-staging`:

```sh
# Normal day-2 start/recreate (no rebuilds):
./infra/deploy-staging.sh

# Rebuild the repo-built images before starting:
STAGEA_BUILD_SHELL=1 STAGEA_BUILD_SHOP=1 ./infra/deploy-staging.sh
```

Start services selectively when needed, for example:

```sh
./infra/deploy-staging.sh --wait auth
```

The shop build expects the `shop/` source tree at `/opt/stagea-staging/shop`.
Staging is a real git checkout of `main` with the pinned `shop` submodule
initialized (the production host does not check out that submodule). The external Saleor GraphQL endpoint and channel are
the same as production (`stageastuff`), so staging checkout tests create real
orders in that channel until a staging channel is configured.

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

## Shell config note

`shell/` service URLs (`FORUM_URL`, `WIKI_URL`, `BLOG_URL`) are runtime server
env values (`access: "secret"` in `shell/astro.config.mjs`), so the same shell
image works in staging and production without baking localhost links into the
build. The canonical origin comes from the build-time `PUBLIC_SITE_URL` arg
(default `https://stageastuff.com`; staging override sets the staging origin).
