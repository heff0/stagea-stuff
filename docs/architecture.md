# Stagea Architecture

Visibility-first map of what runs, what we build, and what is still empty.
Product decisions (hosts, licensing, identity choice) stay in
**[site-plan.md](./site-plan.md)** — this file is the picture people open first.

From-zero clone vs go-live: **[install-guides.md](./install-guides.md)**.
Glossary: **Astro Shell** / **Shell Edge**, **Keycloak OIDC IdP**, **Submodules**,
**Directus Parts API** — [DOCUMENTATION_GUIDE.md](./DOCUMENTATION_GUIDE.md).

---

## Remaining gaps

These are **not** implemented. Do not assume they exist because a later-phase
plan or env placeholder mentions them.

| Gap | Reality today |
| :--- | :--- |
| Backups | Slice 7 **in repo**. `infra/backup.sh` / `infra/restore.sh` + `infra/systemd/stagea-backup.timer`. Operator still must fill `RESTIC_*`, run `--init`, enable the timer, and complete a restore drill. |
| GHCR / image supply chain | Slice 8 in repo. `deploy.yml` publishes `ghcr.io/heff0/stagea-shell` and `ghcr.io/heff0/stagea-shop` (`:<sha>` + `:main`). Compose uses `${SHELL_IMAGE}` / `${SHOP_IMAGE}`; `build:` remains a host fallback. [ci-cd.md](./deployment/ci-cd.md). First merge still needs both GHCR packages made public. |
| Scaling after go-live | Decision record: [scaling_plan.md](./deployment/scaling_plan.md). Stay on Compose through 1,000 users unless RAM/disk inequalities fire. |
| **Keycloak OIDC IdP** | Implemented in Compose (`auth` + `auth-db`, Keycloak 26.8.4, realm `stagea` imported from `services/auth/realm-stagea.json`). Both coolploy stacks have a realm `admin` user in `global-admins`, group→role mappings, and confidential client secrets vaulted. Remaining: per-service OIDC login migration (Shell, forum, wiki, blog, shop, parts). See [services/auth/README.md](../services/auth/README.md). |
| **Directus Parts API** | Implemented in Compose (`parts` + `parts-db`, Directus 12.8.0). Both coolploy stacks have a starter `parts` collection, read-only `Catalog Reader` policy/role, and `shell@stageastuff.com` static token. Remaining: extend the catalogue schema in Directus admin. See [services/parts-api/README.md](../services/parts-api/README.md). |
| Blog in production | Ghost 6.72 + MySQL 8.4 are in `infra/compose.yaml` (slice 9). First-run owner setup and Content API key are in [LAUNCH_GUIDE.md](./deployment/LAUNCH_GUIDE.md). |
| Shop in production | Implemented in Compose (`shop` storefront built from `shop/` via `infra/shop.Dockerfile`; external Saleor GraphQL at `shop.heff.industries`, channel `stageastuff`). No Saleor backend in this repo. Remaining: GHCR publish enabled/public + optional Saleor webhook wiring. |
| Observability | Slice 10 not started. Phase 1 healthchecks exist; no uptime probe or disk alert. |
| Independent Shell deploys | Implemented: `./infra/deploy.sh --module shell` and path-filtered `deploy.yml`. Default `./infra/deploy.sh` is still full-stack. [ci-cd.md](./deployment/ci-cd.md). |
| Submodule SHAs in site-plan §2 | May lag gitlinks after Dependabot bumps. Trust `git submodule status`. |
| Target monorepo (`apps/`, `packages/`, Turbo) | Not scaffolded. Current tree is `shell/` + **Submodules** + `infra/` + empty placeholders. |
| Repo-level LICENSE | Stagea glue (docs, `infra/`, `shell/`) has no root license file yet. |

---

## Production request path (Phase 1 + Phase 3)

Only Caddy binds host ports `80` and `443` (on coolploy, Caddy is internal HTTP
on `:5314` behind the Cloudflare Tunnel via `infra/compose.coolploy.yaml`). Redis,
MariaDB, MySQL, PostgreSQL, Keycloak, Directus, and shop have no public IPs.
Image pins, named volumes, and service map:
[production_plan.md §3](./deployment/production_plan.md#3-service-map)
(do not copy that table here).

```mermaid
flowchart LR
  Browser --> DNS
  DNS --> Caddy["Caddy :443 TLS"]
  Caddy -->|"stageastuff.com"| Shell["Astro Shell"]
  Caddy -->|"forum."| Forum["NodeBB"]
  Caddy -->|"wiki."| Wiki["MediaWiki"]
  Caddy -->|"blog."| Blog["Ghost"]
  Caddy -->|"shop."| Shop["Saleor Storefront"]
  Caddy -->|"auth."| Auth["Keycloak"]
  Caddy -->|"parts."| Parts["Directus"]
  Forum --> Redis["Redis internal"]
  Wiki --> MariaDB["MariaDB internal"]
  Blog --> MySQL["MySQL internal"]
  Auth --> AuthDB["PostgreSQL internal"]
  Parts --> PartsDB["PostgreSQL internal"]
  Shop --> Saleor["External Saleor GraphQL"]
```

`www.stageastuff.com` and `app.stageastuff.com` are Caddy permanent redirects
to the apex. They are not application processes.

Operator how: [GO_LIVE.md](./deployment/GO_LIVE.md). After initial setup:
`./infra/deploy.sh`.

---

## Monorepo: what we build vs what we pull

```mermaid
flowchart TB
  subgraph weBuild ["We build from this repo"]
    ShellSrc["shell/ — Astro Shell / Shell Edge"]
    ShopSrc["shop/ + infra/shop.Dockerfile — Saleor Storefront"]
    InfraSrc["infra/ — compose.yaml, Caddyfile, deploy.sh"]
  end

  subgraph officialImages ["Production: official images"]
    CaddyImg["caddy"]
    NodeBBImg["NodeBB"]
    MWImg["MediaWiki"]
    RedisImg["Redis"]
    MariaImg["MariaDB"]
    GhostImg["Ghost + MySQL"]
    KeycloakImg["Keycloak + PostgreSQL"]
    DirectusImg["Directus + PostgreSQL"]
  end

  subgraph submodules ["Submodules — local development only"]
    ForumSrc["forum/ → NodeBB/NodeBB"]
    WikiSrc["wiki/ → wikimedia/mediawiki"]
    BlogSrc["blog/ → TryGhost/Ghost"]
    StorefrontSrc["shop/ → saleor/storefront"]
  end

  subgraph serviceDirs ["Service glue — in repo"]
    AuthDir["services/auth/ — Keycloak realm + dev Compose"]
    PartsDir["services/parts-api/ — Directus dev Compose"]
  end
```

Production **does not** clone **Submodules**. `forum/`, `wiki/`, and `blog/`
on the VPS stay unpopulated; Compose pulls official images. `shop` is built
from the pinned submodule revision with `infra/shop.Dockerfile` (the upstream
Dockerfile plus the Next.js partialPrefetching workaround) in CI, and published
as `ghcr.io/heff0/stagea-shop`; production pulls that image.

Local development **does** clone **Submodules**. Install index:
[install-guides.md](./install-guides.md).

`infra/homepage/` is a local-dev hub (`localhost:8090`). It is not on the
production request path.

---

## Module independence

**Requirement:** a deploy of the **Astro Shell** must not restart forum or wiki
(or their Redis / MariaDB). Those processes hold user-generated state; bouncing
them for a Shell image rebuild is an availability bug.

Default `./infra/deploy.sh` still reconciles the whole file (first-run / dispatch
`module=all`). Routine Shell changes use `--module shell` (`up -d --no-deps
shell`) from [deploy.yml](../.github/workflows/deploy.yml) so forum and wiki
stay up. See [ci-cd.md](./deployment/ci-cd.md).

---

## Live vs planned

Do not copy the subdomain table. **[site-plan.md §2](./site-plan.md#2-subdomain-map)**
is SSOT.

Short status:

* **Live in production Compose:** apex **Astro Shell**, `forum.` NodeBB + Redis,
  `wiki.` MediaWiki + MariaDB, `blog.` Ghost + MySQL, `shop.` Saleor Storefront
  (external Saleor API), `auth.` Keycloak + PostgreSQL, `parts.` Directus +
  PostgreSQL, Caddy TLS, `www`/`app` redirects.
* **First-run setup completed on both coolploy stacks (2027-01-01):** forum/wiki/blog
  installers, Keycloak realm admin/groups/client secrets, Directus starter `parts`
  collection + read-only role/token, Ghost Content API key (credentials in Vaultwarden).
* **Phased later:** observability (slice 10); content authoring and SMTP/mail
  configuration; per-service OIDC login migration
  and Saleor webhook wiring (slice 11 follow-ups). Ordered list:
  [production_plan.md §7](./deployment/production_plan.md#7-vertical-slices).

---

## Identity

The **Keycloak OIDC IdP** ([site-plan.md §3](./site-plan.md#3-identity-layer))
is deployed as `auth` + `auth-db` at `https://auth.stageastuff.com`. Realm
`stagea` and its six clients (`shell-client`, `forum-client`, `wiki-client`,
`blog-client`, `shop-client`, `parts-client`), groups, and client roles are
imported from [services/auth/realm-stagea.json](../services/auth/realm-stagea.json)
on first boot. The bootstrap admin comes from `AUTH_ADMIN_USERNAME` /
`AUTH_ADMIN_PASSWORD` (master realm).

Per-service OIDC login integration (Shell edge session exchange, NodeBB,
MediaWiki, Ghost, storefront, Directus) is still being migrated one service at
a time; until then services can keep their local first-run admin wizards while
Keycloak is ready for SSO.

---

## Secrets, volumes, and TLS

| What | Where it lives |
| :--- | :--- |
| Production secrets | `infra/.env` on the host (`chmod 600`, gitignored). Inventory: `infra/.env.example`. Copy from a password manager; never commit. |
| TLS | Caddy obtains Let's Encrypt certs. Material persists in the `caddy_data` named volume. Do not delete that volume. |
| Application state | Compose named volumes (`forum_data`, `forum_uploads`, `forum_redis_data`, `wiki_images`, `wiki_config`, `wiki_db_data`, `blog_content`, `blog_db_data`, `auth_db_data`, `parts_db_data`, `parts_uploads`, `parts_extensions`, `caddy_data`, `caddy_config`). Full list and backup *intent*: [production_plan.md §3](./deployment/production_plan.md#3-service-map) and [§8](./deployment/production_plan.md#8-backup-and-restore-minimum). |
| Wiki `LocalSettings.php` | Not in git. Persisted in `wiki_config` via [GO_LIVE.md §5.2](./deployment/GO_LIVE.md#52-mediawiki). |

Never `docker compose down -v` — `-v` deletes those volumes.

---

## Related

* [From-Zero Install Guides](./install-guides.md)
* [System-Wide 12-Factor Compliance](./12_factor_compliance.md)
* [Executive Architecture & Quality Report](./EXECUTIVE_AUDIT_REPORT.md)
* [Production Deployment Plan](./deployment/production_plan.md)
* [Scaling Plan](./deployment/scaling_plan.md)
* [Production Spin-Up Runbook](./deployment/GO_LIVE.md)
* [Platform Master Site-Plan](./site-plan.md)
* [Documentation Guide](./DOCUMENTATION_GUIDE.md)
