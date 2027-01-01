# Stagea Platform: Per-Service Setup & Troubleshooting

This guide provides step-by-step instructions for initial local deployment of each platform submodule, along with troubleshooting protocols for common issues encountered during setup.

---

```mermaid
graph TD
    A[Central Keycloak IdP] -->|SSO Core| B[Astro Shell Edge]
    A -->|OAuth2| C[NodeBB Forum]
    A -->|OpenIDConnect| D[MediaWiki]
    A -->|Staff SSO| E[Ghost Blog]
    A -->|API Auth| F[Directus Parts API]
```

---

## 1. NodeBB Forum (`forum/`)

NodeBB is our Node.js-based forum engine. It relies on a fast-key backing store (Redis) or database (MongoDB/PostgreSQL).

### Initial Setup Steps
1. **With Docker (Recommended)**:
   Navigate to `/forum` and launch the Compose stack. (Select PostgreSQL or Redis variant):
   ```bash
   cd forum
   docker compose -f docker-compose-redis.yml up -d
   ```
2. **Native Host Setup**:
   If running without Docker, ensure Redis is active on localhost, then run:
   ```bash
   pnpm install
   ./nodebb setup
   # Follow prompt: URL = http://localhost:4567, Database = redis, host = 127.0.0.1
   ./nodebb start
   ```

### Troubleshooting & Setup Gaps
* **Error: `Redis connection to 127.0.0.1:6379 failed`**
  * *Cause*: Local Redis is either offline or blocked by a system password.
  * *Fix*: Verify Redis is active on the host with `redis-cli ping` (should reply `PONG`). If using Docker, ensure the `nodebb` container is on the same Docker bridge network as your `redis` container.
* **Error: `NodeBB Admin creation fails in terminal`**
  * *Cause*: Node version mismatch. NodeBB `master` requires Node.js `20.x` or newer.
  * *Fix*: Check version with `node -v` and use Node 20/22 via `nvm` or `fnm`: `fnm use 20`.

---

## 2. MediaWiki (`wiki/`)

MediaWiki is our PHP/Apache content engine. It requires a MySQL/MariaDB database.

### Initial Setup Steps
1. **Configure Environment Variables**:
   MediaWiki container requires your local Host UID/GID to bind-mount folders cleanly:
   ```bash
   cd wiki
   printf 'MW_DOCKER_UID=%s\nMW_DOCKER_GID=%s\n' "$(id -u)" "$(id -g)" > .env
   docker compose up -d
   ```
2. **Install PHP Dependencies**:
   First boot will return an HTTP 500 error because composer packages are not downloaded:
   ```bash
   docker exec -w /var/www/html/w wiki-mediawiki-1 composer install --no-dev --no-interaction
   ```
3. **Execute Browser Installer**:
   Open [http://localhost:8080/w/mw-config/index.php](http://localhost:8080/w/mw-config/index.php) and follow the installer to configure database details.
4. **Deploy LocalSettings**:
   Download the generated `LocalSettings.php` at the end of the installation and save it into your `/wiki` directory. Restart the container: `docker compose restart`.

### Troubleshooting & Setup Gaps
* **Error: `LocalSettings.php not found` on container reboot**
  * *Cause*: The file was downloaded but not copied into the correct root mount.
  * *Fix*: Ensure `LocalSettings.php` resides in the `/wiki` folder on your host machine (it is bind-mounted directly to `/var/www/html/w/LocalSettings.php` inside the container).
* **Error: `Extension VisualEditor is not loaded`**
  * *Cause*: Extension files are missing or require manual activation.
  * *Fix*: Open your `LocalSettings.php` and append:
    ```php
    wfLoadExtension( 'VisualEditor' );
    ```

---

## 3. Ghost Blog (`blog/`)

Ghost is a fast, Node.js-based headless CMS structured inside a `pnpm` monorepo workspace.

### Initial Setup Steps
1. **Initialize Casper Theme Submodules**:
   ```bash
   cd blog
   git submodule update --init --recursive
   ```
2. **Install Workspace Dependencies**:
   ```bash
   pnpm install --frozen-lockfile
   ```
3. **Start the Port-Conflict Guarded Dev Stack**:
   Use our custom override script to prevent Ghost from overriding standard Redis and Mailpit ports:
   ```bash
   cd ..
   ./infra/blog-dev.sh
   # Serves blog at http://localhost:2368/ and mailpit at http://localhost:18025/
   ```

### Troubleshooting & Setup Gaps
* **Error: `pnpm setup or install fails with node-gyp build failures`**
  * *Cause*: Ghost's sqlite3 dependency requires local compiler tools (GCC/g++ or Xcode tools).
  * *Fix*: Ensure build tools are installed. On macOS, run `xcode-select --install`. On Debian/Ubuntu, run `sudo apt-get install build-essential`.
* **Error: `Nx cache failures during ghost-monorepo build`**
  * *Cause*: Old compilation files exist inside the monorepo cache.
  * *Fix*: Clear the build cache and retry:
    ```bash
    pnpm nx reset
    pnpm install
    ```

---

## 4. Saleor Storefront (`shop/`)

The Saleor storefront is a Next.js web client that queries a Saleor GraphQL API.

### Initial Setup Steps
1. **Set Up Local Envs**:
   Create a local configuration mapping pointing to your GraphQL core:
   ```bash
   cd shop
   cat > .env <<EOF
   NEXT_PUBLIC_SALEOR_API_URL=http://localhost:8000/graphql/
   NEXT_PUBLIC_STOREFRONT_URL=http://localhost:3000
   NEXT_PUBLIC_DEFAULT_CHANNEL=default-channel
   EOF
   ```
2. **Install & Run Storefront**:
   ```bash
   pnpm install --frozen-lockfile
   pnpm dev
   ```

### Troubleshooting & Setup Gaps
* **Error: `GraphQL query returns empty arrays or CORS blocks`**
  * *Cause*: The Saleor API core at `localhost:8000` is either offline, unseeded, or refuses connections from port `3000`.
  * *Fix*: Launch the backend core (`saleor-platform`) and verify that your default channel is seeded. Ensure your browser respects local cookie origins when receiving CORS headers.
* **Error: `Next.js port 3000 already in use`**
  * *Cause*: Another Next/React app is claiming port 3000 on your host.
  * *Fix*: Next.js will automatically fall back to port `3001` or `3002`. Update your `.env` parameter `NEXT_PUBLIC_STOREFRONT_URL` to match the fallback port.

---

## 5. Keycloak SSO (`services/auth/`)

Keycloak is the OIDC IdP, running as `auth` + `auth-db` in
`infra/compose.yaml` at `https://auth.stageastuff.com` (official
`quay.io/keycloak/keycloak:26.8.4`, PostgreSQL `16.16-alpine`). No host ports
are published in production; the local dev stack lives in
`services/auth/compose.yaml` and exposes admin console on
`http://localhost:18080/admin/`.

### Local development

```bash
docker compose -f services/auth/compose.yaml up -d
curl -fsS http://localhost:18080/realms/stagea/.well-known/openid-configuration
```

Local defaults (dev-only): admin `admin` / `stagea-dev-only`, Postgres
`keycloak` user in the `auth_db_data` volume. Teardown:
`docker compose -f services/auth/compose.yaml down -v`.

### Production first boot

1. Fill `AUTH_DB_NAME`, `AUTH_DB_USER`, `AUTH_DB_PASSWORD`,
   `AUTH_ADMIN_USERNAME`, and `AUTH_ADMIN_PASSWORD` in `infra/.env`
   (all required; unique password).
2. `./infra/deploy.sh --skip-git-pull --module auth` (or a full deploy).
   `auth` waits for `auth-db` healthy, runs `start --import-realm`, and imports
   `services/auth/realm-stagea.json` on first boot (`IGNORE_EXISTING` on later
   boots). It creates realm `stagea`, clients
   `shell-client`,`forum-client`,`wiki-client`,`blog-client`,`shop-client`,
   `parts-client`, per-client roles, groups, and a `groups` token mapper.
   `shell-client` is a public PKCE client; the other clients are confidential
   with Keycloak-generated secrets (retrieve them in the admin console →
   Clients → client → Credentials and store them in the vault).
3. Open `https://auth.stageastuff.com/admin/` (`AUTH_ADMIN_*`, master
   realm), create realm users and group memberships for `stagea`, and complete
   per-service OIDC login migration one service at a time. On both coolploy
   stacks, realm `stagea` has an `admin` user in `global-admins` with realm
   role `global-admin`, and the admin/editor groups are mapped to the matching
   per-client roles; the confidential client secrets are saved in the
   Vaultwarden sub-app credentials items.
4. Verify:
   `curl -fsS https://auth.stageastuff.com/realms/stagea/.well-known/openid-configuration`
   advertises issuer `https://auth.stageastuff.com/realms/stagea`.

Realm changes after first boot belong in the admin console / realm export; the
JSON file is the bootstrap seed.

### Troubleshooting & Setup Gaps
* **Error: `Database connection timeouts on boot`**
  * *Cause*: The Keycloak container booted faster than PostgreSQL was ready.
  * *Fix*: `auth` already uses `depends_on: auth-db: condition: service_healthy`; check `docker compose logs auth-db` and keep the provided PostgreSQL healthcheck.
* **Error: admin login rejected after redeploy**
  * *Cause*: `AUTH_ADMIN_*` only bootstraps the master-realm admin on first run; changing env later does not reset an existing admin.
  * *Fix*: sign in with the original credentials or reset the admin user in Keycloak/DB, then update `infra/.env` to match.
* **Health endpoint**: the UBI-minimal Keycloak image has no curl/wget; Compose probes `http://127.0.0.1:9000/health/ready` with bash `/dev/tcp` (`KC_HEALTH_ENABLED=true`).

---

## 6. Directus Parts API (`services/parts-api/`)

Directus provides the parts catalog API and admin back-office, running as
`parts` + `parts-db` in `infra/compose.yaml` at
`https://parts.stageastuff.com` (official `directus/directus:12.8.0`,
PostgreSQL `16.16-alpine`). No host ports in production; the local dev stack
in `services/parts-api/compose.yaml` exposes `http://localhost:8055`.

### Local development

```bash
docker compose -f services/parts-api/compose.yaml up -d
curl -fsS http://localhost:8055/server/ping     # -> pong
```

Admin console: `http://localhost:8055/admin/` (dev defaults:
`admin@stageastuff.com` / `stagea-dev-only`). Teardown:
`docker compose -f services/parts-api/compose.yaml down -v`.

### Production first boot

1. Fill `PARTS_DB_NAME`, `PARTS_DB_USER`, `PARTS_DB_PASSWORD`,
   `PARTS_KEY`, `PARTS_SECRET`, `PARTS_ADMIN_EMAIL`, and
   `PARTS_ADMIN_PASSWORD` in `infra/.env`. `PARTS_KEY` and `PARTS_SECRET`
   must be long, stable random values (session/field encryption).
2. `./infra/deploy.sh --skip-git-pull --module parts` (or a full deploy).
   Directus creates its system schema on first boot and bootstraps the admin
   user from `PARTS_ADMIN_EMAIL` / `PARTS_ADMIN_PASSWORD`.
3. Sign in at `https://parts.stageastuff.com/admin/`, then create the parts
   collections, roles, and API tokens the Shell/catalog will use. Both coolploy
   stacks include a starter `parts` collection (`part_number`, `name`, `slug`,
   `description`, `category`, `generation`, `condition`, `price`, `currency`,
   `in_stock`), a `Catalog Reader` policy/role with `read` permission, and a
   `shell@stageastuff.com` API user with the static token from Vaultwarden.
4. Verify `curl -fsS https://parts.stageastuff.com/server/ping` returns `pong`.

Uploads persist in the `parts_uploads` named volume and extensions in
`parts_extensions`; the schema lives in `parts_db_data`. `infra/backup.sh`
adds `parts-postgres.sql` plus those volumes; `infra/restore.sh` imports the
dump into a throwaway project.

### Troubleshooting & Setup Gaps
* **Health endpoint**: Directus 12 returns `403` on `/server/health` without
  auth on this setup; Compose healthchecks `/server/ping` (returns `pong`)
  instead. Use `/server/info` for project metadata.
* **API file upload errors (Disk write permissions)**
  * *Cause*: Directus runs as an unprivileged user; a bind-mounted uploads
  directory without write access fails.
  * *Fix*: production uses the named volume `parts_uploads` (no host chmod
  needed). If you switch to a bind mount, grant write access to
  `services/parts-api/uploads` (for example `chmod -R 777`).
* **Admin password reset**: `PARTS_ADMIN_PASSWORD` bootstraps only the first
  admin; change/reset passwords in the Directus admin console afterwards.

---

## 🔗 Related Documentation & Compliance References

* 🧭 **[Platform Master Site-Plan](../site-plan.md)** — Overall multi-site architecture, subdomain map, and current monorepo statuses.
* ⭐️ **[System 12-Factor Compliance Audit](../12_factor_compliance.md)** — Comprehensive review of Stagea monorepo compliance with all twelve principles from 12factor.net.
* 🚀 **[Development Stack Deployment Guide](./README.md)** — Entry point for deploying the entire local developer stack and managing port maps.
* 🐳 **[Shell Production Deployment Guide](./shell_deployment.md)** — Detailed specification for staging/production Astro Shell setups (Nginx conf, envs).
