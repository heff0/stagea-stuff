# `infra/`

Stagea-monorepo infrastructure glue. Lives in the parent repo so it can be edited and committed without touching any submodule.

## Production Compose (Phase 1 + blog + Phase 3)

Production is **one** Compose file, **one** Caddy container on host ports `80`/`443`, and every other process on the internal `stagea-net` network. Only two images are built from this repository: the **Astro Shell** and the **Saleor Storefront** (`shop`). **Submodules** (`forum/`, `wiki/`, `blog/`, `shop/`) are not cloned or bind-mounted in production — the official upstream images run forum/wiki/blog, and `shop` is built from `infra/shop.Dockerfile` (the upstream Dockerfile plus the Next.js partialPrefetching workaround) in CI or locally. Phase 3 (`auth` Keycloak, `parts` Directus, `shop` storefront) lives in this same file.

Service map, named volumes, and phases: [production_plan.md §3](../docs/deployment/production_plan.md#3-service-map). After go-live (RAM/disk inequalities, 1,000+ users): [scaling_plan.md](../docs/deployment/scaling_plan.md).

Apex is the Shell now (`https://stageastuff.com` → `shell:4321`). `infra/caddy/placeholder.html` is leftover from the edge-skeleton slice and is unused by Caddy.

### Image pins

Phase 1 pins confirmed 2026-08-16. Ghost `6.72` and MySQL `8.4` confirmed 2026-10-24. Phase 3 pins: Keycloak `26.8.4`, Directus `12.8.0`, PostgreSQL `16.16-alpine` (2026-12-31).

| Service | Image | Notes |
| :--- | :--- | :--- |
| `caddy` | `caddy:2.10-alpine` | Docker Hub. Admin API health on `:2019` is not published to the host. |
| `shell` | `${SHELL_IMAGE}` default `ghcr.io/heff0/stagea-shell:main` | Published by [deploy.yml](../.github/workflows/deploy.yml) on `main`. `build: ../shell` remains a host fallback (`SHELL_IMAGE=stagea-shell:local` and `up --build`). See [ci-cd.md](../docs/deployment/ci-cd.md). |
| `forum` | `ghcr.io/nodebb/nodebb:4.15` | **`nodebb/docker:4.4` does not exist** on Docker Hub (no 4.x tags). Official images moved to GitHub Container Registry. Pin is the current 4.x minor (`v4.15.0`, 2026-08-12). |
| `forum-redis` | `redis:7.4-alpine` | AOF + `requirepass`. Redis hostname is the Compose service name `forum-redis`. |
| `wiki` | `mediawiki:1.43` | Official LTS. Serves at `/` (document root), not `/w/`. |
| `wiki-db` | `mariadb:11.4` | Official LTS. No host port. |
| `blog` | `ghost:6.72` | Official minor (2026-10). Not `:6` or `:latest`. Listens on `2368` inside the network only. |
| `blog-db` | `mysql:8.4` | Official 8.4 LTS minor. Not `:8`, `:lts` (that tag is 9.x), or `:latest`. No host port. |
| `shop` | `${SHOP_IMAGE}` default `ghcr.io/heff0/stagea-shop:main` | Saleor Storefront (Next.js standalone). Built from `shop/` with `infra/shop.Dockerfile` (upstream Dockerfile + vercel/next.js#100621 partialPrefetching workaround). Published by `publish-shop` in [deploy.yml](../.github/workflows/deploy.yml). Talks to the external Saleor GraphQL API; no Saleor backend container. |
| `auth` | `quay.io/keycloak/keycloak:26.8.4` | Official Keycloak. Realm `stagea` imported on first boot from `services/auth/realm-stagea.json`; `KC_HOSTNAME=https://auth.stageastuff.com`. No host port. |
| `auth-db` | `postgres:16.16-alpine` | Official PostgreSQL for Keycloak. Volume `auth_db_data`. No host port. |
| `parts` | `directus/directus:12.8.0` | Official Directus. Admin bootstrapped from `PARTS_ADMIN_EMAIL`/`PARTS_ADMIN_PASSWORD`; uploads/extensions in `parts_uploads`/`parts_extensions`. No host port. |
| `parts-db` | `postgres:16.16-alpine` | Official PostgreSQL for Directus. Volume `parts_db_data`. No host port. |

Never `:latest`. Never `docker compose down -v` (that deletes named volumes).

### One command

After one-time host setup ([slice 1](../docs/deployment/cards/slice_01_host_baseline.md)) and filling in `infra/.env`:

```bash
./infra/deploy.sh
```

From any cwd. The script resolves the repo root from its own path. It:

1. Fails fast if `infra/.env` is missing, world-readable, more permissive than `0640`, or missing a required key (changes nothing).
2. Fails fast if Docker is down or Compose v2 is missing.
3. `git pull --ff-only` on the current branch.
4. `docker compose -f infra/compose.yaml --env-file infra/.env pull`
5. `docker compose -f infra/compose.yaml --env-file infra/.env up -d --remove-orphans`
6. Waits until `caddy`, `shell`, `forum`, `forum-redis`, `wiki`, `wiki-db`, `blog`, `blog-db`, `shop`, `auth`, `auth-db`, `parts`, and `parts-db` are `healthy` (default 180s; override with `DEPLOY_HEALTH_TIMEOUT`). First Ghost/Keycloak boots often need `DEPLOY_HEALTH_TIMEOUT=300`.
7. Prints a summary table (service, health, image, public URL).
8. Exits non-zero if anything is unhealthy — and does **not** `down` the stack.

```bash
./infra/deploy.sh --check          # preflight only; no git, pull, or up
./infra/deploy.sh --skip-git-pull  # skip step 3 (pinned rollbacks)
./infra/deploy.sh --module shell   # pull + up --no-deps shell only
./infra/deploy.sh --module forum   # forum-redis, then forum (not wiki/caddy)
./infra/deploy.sh --module wiki    # wiki; wiki-db only if missing/unhealthy
./infra/deploy.sh --module wiki --with-db
./infra/deploy.sh --module blog    # blog; blog-db only if missing/unhealthy
./infra/deploy.sh --module blog --with-db
./infra/deploy.sh --module auth    # auth; auth-db only if missing/unhealthy
./infra/deploy.sh --module auth --with-db
./infra/deploy.sh --module parts   # parts; parts-db only if missing/unhealthy
./infra/deploy.sh --module parts --with-db
./infra/deploy.sh --module shop    # shop only
./infra/deploy.sh --module caddy   # reload Caddyfile, or recreate caddy only
DEPLOY_HEALTH_TIMEOUT=300 ./infra/deploy.sh   # first-run NodeBB/Keycloak can exceed 180s
```

`--module` still preflights `.env` and Docker, pulls **only** the target services, `up -d --no-deps --remove-orphans` those services, and health-waits those services. It never `down`s the stack. CI path-filters and SSH are documented in [ci-cd.md](../docs/deployment/ci-cd.md).

Rollback the Astro Shell without touching forum or wiki:

```bash
SHELL_IMAGE=ghcr.io/heff0/stagea-shell:<previous-sha> \
  ./infra/deploy.sh --skip-git-pull --module shell
```

The one command does **not** provision hosts, edit DNS, generate secrets, run the NodeBB, MediaWiki, or Ghost installers, or migrate data. A Caddyfile change on an already-running edge does not apply until `./infra/deploy.sh --module caddy` (plain `up -d` does not reload the bind-mounted file).

### Escape hatch

If `deploy.sh` is missing, production still deploys:

```bash
docker compose -f infra/compose.yaml --env-file infra/.env up -d
```

Always from the **repository root**, with `-f infra/compose.yaml --env-file infra/.env`.

### coolploy profile / Cloudflare Tunnel

Hosts whose `:80`/`:443` are already owned by another proxy (for example the **coolploy** staging CT, where Dokploy Traefik owns 80/443 and a Cloudflare Tunnel fronts Caddy) use the repo-tracked override:

```bash
./infra/deploy-coolploy.sh          # builds shell, then compose up -d with the override
# or:
docker compose -f infra/compose.yaml -f infra/compose.coolploy.yaml \
  --env-file infra/.env up -d
```

`compose.coolploy.yaml` moves Caddy to internal HTTP-only `127.0.0.1:5314` (loopback-only; the Cloudflare Tunnel connector is the only expected client) and mounts `Caddyfile.coolploy` (Cloudflare edge TLS, HTTP→HTTPS via `CF-Visitor`, all service routes including `shop`/`auth`/`parts`). `deploy-coolploy.sh` builds only `shell`; build `shop` separately from a temporary checkout (`infra/shop.Dockerfile`) and tag it as `SHOP_IMAGE=stagea-shop:local` unless pulling the public GHCR image. The Cloudflare Tunnel ingress for every `*.stageastuff.com` host points at `http://<host>:5314`; no Access in front of public storefront/content.

Supporting commands (not part of the deploy path):

```bash
docker compose -f infra/compose.yaml --env-file infra/.env logs -f <service>
docker compose -f infra/compose.yaml --env-file infra/.env ps
```

### Backups (slice 7)

Separate from `./infra/deploy.sh`. Capture floor: [production_plan.md §8](../docs/deployment/production_plan.md#8-backup-and-restore-minimum).

```bash
# once: install restic on the host, fill RESTIC_* + AWS_* in infra/.env
./infra/backup.sh --init
./infra/backup.sh            # dump + restic push + forget
./infra/backup.sh --list

# restore drill into a throwaway Compose project (type the snapshot id to confirm)
./infra/restore.sh --list
./infra/restore.sh <snapshot-id>
# on a host where Caddy cannot bind 80/443 (e.g. Coolify prod host):
# STAGEA_RESTORE_SKIP_CADDY=1 ./infra/restore.sh <snapshot-id>
```

Nightly schedule is a **host systemd timer** (not a Compose sidecar — no `docker.sock`):

```bash
sudo cp infra/systemd/stagea-backup.service infra/systemd/stagea-backup.timer /etc/systemd/system/
# unit runs as root by default because /opt/stagea/infra/.env is root-owned 0600;
# no separate deploy user is required. Edit WorkingDirectory= if the clone is not /opt/stagea.
sudo systemctl daemon-reload
sudo systemctl enable --now stagea-backup.timer
systemctl list-timers stagea-backup.timer
```

`RESTIC_PASSWORD` ≠ object-storage keys. Bucket provider ≠ VPS provider. Never `compose down -v` as a backup or restore step. `infra/.env` is not in the restic snapshot — password manager only.

Optional `STAGEA_BACKUP_PING_URL` (Uptime Kuma push URL) is pinged `status=up` after a successful backup and `status=down` on failure; keep it in `infra/.env` (0600) and treat it as a secret.

Local/dev checkouts can seed submodules at pinned gitlink SHAs without touching .env, volumes, or containers:

```bash
./infra/seed-submodules.sh --check   # report only; exit 1 if missing/dirty/mismatched
./infra/seed-submodules.sh shop      # seed one path, or omit paths for all
```

### Secrets

```bash
cp infra/.env.example infra/.env
# fill real values; openssl rand -base64 32 for passwords
chmod 600 infra/.env
```

`infra/.env` is gitignored. `infra/.env.example` is the inventory and is tracked. Phase 3 keys are now real, required config: `AUTH_DB_*`/`AUTH_ADMIN_*` for Keycloak, `PARTS_DB_*`/`PARTS_KEY`/`PARTS_SECRET`/`PARTS_ADMIN_*` for Directus, and `NEXT_PUBLIC_SALEOR_API_URL`/`NEXT_PUBLIC_STOREFRONT_URL`/`NEXT_PUBLIC_DEFAULT_CHANNEL`/`SHOP_REVALIDATE_SECRET`/`SHOP_ORDER_VIEW_SECRET` for the storefront. `AUTH_CLIENT_SECRET` stays a non-empty placeholder until the Shell OIDC login flow lands (`shell-client` is PKCE public; confidential client secrets are generated by Keycloak and belong in the vault). `GHOST_CONTENT_API_KEY` must be non-empty (`change-me` until the owner wizard). `BLOG_DB_*` are required and must be unique passwords before the next `./infra/deploy.sh`. Ghost mail is explicitly disabled (`mail__transport=stub` plus staff device verification off).

`SHELL_IMAGE` selects the Astro Shell tag (default `ghcr.io/heff0/stagea-shell:main`); `SHOP_IMAGE` selects the Storefront tag (default `ghcr.io/heff0/stagea-shop:main`). CI sets both to git SHA tags. Make both GHCR packages public so the VPS can pull without a token; see [ci-cd.md](../docs/deployment/ci-cd.md). `OBJECT_STORAGE_*` is the disk-scale contract; uploads still live in named volumes until the [scaling plan](../docs/deployment/scaling_plan.md) disk inequality fires.

### First-run: NodeBB wizard

One-time, human. Open `https://forum.stageastuff.com` and complete the setup wizard.

* Database type: **Redis**
* Redis host: `forum-redis` (Compose service name, not `localhost`)
* Redis port: `6379`
* Redis password: `FORUM_REDIS_PASSWORD` from `infra/.env`
* Public URL: `https://forum.stageastuff.com`

Generated config is persisted in the `forum_data` volume (`/opt/config`). Uploads go to `forum_uploads`. Later `up` skips the wizard. See [production_plan.md §5.5](../docs/deployment/production_plan.md#55-per-application-bootstrap-one-time-interactive).

### First-run: MediaWiki LocalSettings persist

One-time, human. Open `https://wiki.stageastuff.com`, run the web installer.

* Database host: `wiki-db`
* Database name / user / password: `WIKI_DB_*` from `infra/.env`

The official `mediawiki` image serves at **`/`**, not `/w/`. Production `WIKI_URL` is `https://wiki.stageastuff.com/`.

`LocalSettings.php` is **not** in git. Named volume `wiki_config` is mounted at `/persist` (not over the docroot). A tiny entrypoint (`infra/wiki/docker-entrypoint.sh`) copies `/persist/LocalSettings.php` into `/var/www/html/LocalSettings.php` on start.

After the installer download:

```bash
# from the repo root, with the downloaded file in the current directory
docker compose -f infra/compose.yaml --env-file infra/.env cp ./LocalSettings.php wiki:/persist/LocalSettings.php
docker compose -f infra/compose.yaml --env-file infra/.env restart wiki
```

Subsequent restarts pick the file up from `wiki_config`. Images persist in `wiki_images`.

### First-run: Ghost owner

One-time, human. See [production_plan.md §5.5](../docs/deployment/production_plan.md#55-per-application-bootstrap-one-time-interactive).

1. DNS `A`/`AAAA` for `blog` → the VPS. Confirm with `dig +short blog.stageastuff.com` before Caddy asks Let's Encrypt for that name.
2. Add `BLOG_DB_NAME`, `BLOG_DB_USER`, `BLOG_DB_PASSWORD`, and `BLOG_DB_ROOT_PASSWORD` to `infra/.env` (unique; `openssl rand -base64 32`). Do not reuse the wiki passwords.
3. `DEPLOY_HEALTH_TIMEOUT=300 ./infra/deploy.sh`. If Caddy was already running, also `./infra/deploy.sh --skip-git-pull --module caddy` so `blog.stageastuff.com` is loaded.
4. Open `https://blog.stageastuff.com/ghost/` and create the owner account.
5. In Ghost admin, create a Content API key (Settings → Integrations → custom integration). Put it in `infra/.env` as `GHOST_CONTENT_API_KEY`, then `./infra/deploy.sh --skip-git-pull --module shell`. On Ghost 6 the working value is the 26-character key secret (not `id:secret`); verify with `curl -fsS "https://blog.stageastuff.com/ghost/api/content/posts/?key=$GHOST_CONTENT_API_KEY"`.

Database host inside Compose is `blog-db` (not `localhost`). Database name, user, and password are `BLOG_DB_*`. Nothing publishes host port `2368` or MySQL `3306`.

Content persists in `blog_content` (`/var/lib/ghost/content`). MySQL data is in `blog_db_data`. `./infra/backup.sh` runs `mysqldump --single-transaction` and tars both volumes. `./infra/restore.sh` restores `blog_content` and imports `blog-mysql.sql` (it does not unpack `blog_db_data` over a live data directory).

Mail is **explicitly disabled**: `mail__transport=stub` (nodemailer accepts and drops) and `security__staffDeviceVerification=false`, so owner setup does not wait on a mailer that cannot send. Do not switch this to `Direct` — the image has no sendmail, and that fails quietly. To enable delivery, set SMTP (`mail__transport=SMTP` plus `mail__options__*`) and only then turn staff device verification back on.

The Shell already receives `GHOST_CONTENT_API_KEY` and `BLOG_URL`. Search calls the Content API. The home page does not yet render post summaries; that still needs a Shell change after the real key is in `.env`.

### First-run: Keycloak realm (auth)

No web wizard. `auth` imports `services/auth/realm-stagea.json` on first boot into a fresh `auth_db_data` volume and creates the bootstrap admin from `AUTH_ADMIN_USERNAME`/`AUTH_ADMIN_PASSWORD` in the **master** realm. Open `https://auth.stageastuff.com/admin/`, sign in, switch to realm `stagea`, create community users, and add group memberships (`global-admins`, `forum-admins`, `wiki-admins`, `wiki-editors`, `blog-admins`, `shop-admins`, `parts-admins`). `shell-client` is public PKCE; the other clients are confidential with Keycloak-generated secrets (Clients → client → Credentials; store in the vault). Verify with `curl -fsS https://auth.stageastuff.com/realms/stagea/.well-known/openid-configuration`. The realm import is `IGNORE_EXISTING`; later realm changes live in Keycloak/export, not in the JSON file.

### First-run: Directus admin (parts)

No web wizard. `parts` bootstraps the admin user from `PARTS_ADMIN_EMAIL`/`PARTS_ADMIN_PASSWORD` and creates the Directus system schema on first boot. Open `https://parts.stageastuff.com/admin/`, sign in, and create collections/roles/API tokens for the parts catalogue. Both coolploy stacks already have a starter `parts` collection (`part_number`, `name`, `slug`, `description`, `category`, `generation`, `condition`, `price`, `currency`, `in_stock`) and a read-only `Catalog Reader` policy/role with a `shell@stageastuff.com` static token. `PARTS_KEY` and `PARTS_SECRET` must stay stable (session/field encryption). Uploads persist in `parts_uploads`; extensions in `parts_extensions`. Verify with `curl -fsS https://parts.stageastuff.com/server/ping` → `pong`.

### First-run: Saleor Storefront (shop)

No web wizard. `shop` talks to the existing external Saleor GraphQL API (`NEXT_PUBLIC_SALEOR_API_URL`; on coolploy `https://shop.heff.industries/graphql/`) and channel `NEXT_PUBLIC_DEFAULT_CHANNEL` (`stageastuff` on coolploy). The storefront build fetches the Saleor schema at image-build time, so the API URL must be reachable from the builder. Set `SHOP_REVALIDATE_SECRET` (matches Saleor webhook/cache revalidation) and `SHOP_ORDER_VIEW_SECRET` (guest order-view links) in `infra/.env`. Verify `https://shop.stageastuff.com/` redirects to `/<locale>/<channel>` and returns the storefront HTML; if Saleor is down, the storefront shows its error boundary rather than hanging.

### Health

`GET`/`HEAD` `https://stageastuff.com/healthz` returns `200` and `ok` (no auth). Every production service in `infra/compose.yaml`, including `blog`, `shop`, `auth`, and `parts` and their databases, has a Compose `healthcheck` so `deploy.sh` can wait.

---

## Local development (unchanged)

### `homepage/`

A tiny static landing page that links to every service running on the host. Lets you treat `http://localhost:8090/` as the local-dev hub and click through to the forum, wiki, blog, shop, admins, and ops UIs without remembering individual ports.

Bring it up:

```/dev/null/homepage.sh#L1-2
cd infra/homepage && docker compose up -d
# open http://localhost:8090/
```

The container is `stagea-homepage` (`nginx:alpine`), bound to `8090:80`, and `restart: unless-stopped` so it comes back after a Docker Desktop restart. `index.html` is bind-mounted read-only, so edits are visible on browser refresh — no rebuild needed.

### `blog.override.yaml`

A Docker Compose override that resolves the host-port conflicts between Ghost's dev stack (`blog/compose.dev.yaml`) and the saleor-platform stack:

| Service | Upstream host port | After override |
| --- | --- | --- |
| Ghost Redis | `6379:6379` | unexposed (use `docker exec -it ghost-dev-redis redis-cli`) |
| Ghost mailpit SMTP | `1025:1025` | `11025:1025` |
| Ghost mailpit web UI | `8025:8025` | `18025:8025` |
| Ghost mailpit web UI (e2e) | `8026:8025` | `18026:8025` |

The override file uses Compose's `!override` tag to replace the inherited `ports:` lists rather than append to them, which is what allows the SMTP/web ports to move and the Redis port to disappear entirely.

### `blog-dev.sh`

Thin wrapper around `pnpm nx run ghost-monorepo:docker:dev` that:

1. `cd`s into `blog/`.
2. Sets `DEV_COMPOSE_FILES` to include both Ghost's chosen variant (`compose.dev.sqlite.yaml` by default) and `../infra/blog.override.yaml`.
3. Hands off to Nx, which orchestrates the full dev build.

Use it instead of `cd blog && pnpm dev:sqlite` whenever you want Ghost to run alongside the saleor-platform stack.

```/dev/null/usage.sh#L1-3
./infra/blog-dev.sh                # dev:sqlite (default)
./infra/blog-dev.sh dev            # MySQL variant
./infra/blog-dev.sh dev:mailgun    # Mailgun variant
```
