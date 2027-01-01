# Stagea Production Spin-Up

Copy-paste runbook for bringing `stageastuff.com` online. **How**, not why.

- **From zero** (have you cloned yet?): [install-guides.md](../install-guides.md) — this runbook is Path A
- **Why / what** (platform, service map, phases, backups): [Production Deployment Plan](./production_plan.md)
- **Pre-traffic** (full community site + backups before invites): [BOOT_PLAN.md](./BOOT_PLAN.md)
- **Dual-track rollout** (numbered Proxmox KVM + VPS-agnostic steps + security): [ROLLOUT_PLAN.md](./ROLLOUT_PLAN.md)
- **After go-live** (when to resize, split, or cluster): [Scaling Plan](./scaling_plan.md)
- **Access model**: [TAILNET_ACCESS.md](./TAILNET_ACCESS.md) — production is public via Cloudflare Tunnel; staging is **tailnet-only** via Caddy CT (`100.64.0.64`).
- **Implementation slices**: [Production Go-Live Sprint Cards](./cards/README.md)
- **Blog node** (slice 9 operator launch: database keys, DNS, Ghost owner, Content API key, mail, backup drill): [LAUNCH_GUIDE.md](./LAUNCH_GUIDE.md)

Local development is a different target — see [Development Stack Deployment Guide](./README.md#0-local-development-vs-production--read-this-first).

---

## 1. Purpose

After one-time host setup, production is one command. This file is the operator checklist for the full Compose stack — **Astro Shell + forum + wiki + blog**, plus the Phase 3 **Shop storefront**, **Keycloak OIDC IdP**, and **Directus Parts API** wired in `infra/compose.yaml`. Saleor itself stays an external GraphQL backend (this repo runs no Saleor containers). Hosts that already use a reverse proxy/tunnel (the coolploy profile) use `infra/compose.coolploy.yaml` and `infra/deploy-coolploy.sh` as described in [`infra/README.md`](../../infra/README.md#coolploy-profile).

Assumed artifacts (landed by the implementation pass; do not invent a second layout):

| Path | Role |
| :--- | :--- |
| `infra/compose.yaml` | Whole production stack |
| `infra/Caddyfile` | Edge + TLS |
| `infra/.env.example` | Config inventory (copy to `.env`) |
| `infra/deploy.sh` | Routine deploy (full stack or `--module`) |
| [ci-cd.md](./ci-cd.md) | Path-filtered GHCR publish + per-module SSH |

---

## 2. Prerequisites

- [ ] Domain `stageastuff.com` at a registrar / DNS provider you can edit
- [ ] Ubuntu 24.04 LTS VPS: **2 vCPU / 8 GB RAM / 80 GB disk** (any provider). The full stack (Keycloak + Directus + storefront) adds roughly 1 GB steady-state and startup spikes; 4 GB hosts work only with the smaller profile and close memory monitoring.
- [ ] Docker Engine **24+** and Compose **v2** (official apt repo, not distro `docker.io` / `docker-compose` v1)
- [ ] This git repository (clone in §3; no **Submodules** on the host)

---

## 3. Initial setup (ONE TIME)

Tick every box before the first deploy. Details and rationale: [production_plan.md §5](./production_plan.md#5-initial-setup-checklist) and [slice 01 — Host Baseline](./cards/slice_01_host_baseline.md).

### 3.1 DNS

Point at the VPS public IPv4. TTL **300** while iterating. Add matching `AAAA` records if the host has IPv6.

| Record | Name | Required for Phase 1 |
| :--- | :--- | :--- |
| `A` | `stageastuff.com` (apex) | Yes |
| `A` | `www` | Yes |
| `A` | `forum` | Yes |
| `A` | `wiki` | Yes |
| `A` | `blog` | Yes (community core includes the blog) |
| `A` | `shop` | Yes (Phase 3 storefront; external Saleor API required) |
| `A` | `auth` | Yes (Phase 3 Keycloak OIDC IdP) |
| `A` | `parts` | Yes (Phase 3 Directus Parts API) |
| `A` | `app` | Optional (permanent redirect to apex when present) |

On a reverse-proxy/tunnel host, point `shop`, `auth`, and `parts` at the tunnel or Caddy listener instead of a public A record, the same way as the other hosts.

```bash
# Replace with the VPS IPv4. All listed hosts must match before first Caddy start.
dig +short stageastuff.com
dig +short www.stageastuff.com
dig +short forum.stageastuff.com
dig +short wiki.stageastuff.com
dig +short blog.stageastuff.com
dig +short shop.stageastuff.com
dig +short auth.stageastuff.com
dig +short parts.stageastuff.com
```

### 3.2 Host harden

SSH in as a non-root sudo user (the deploy user).

- [ ] Key-only SSH; disable password login and root SSH
- [ ] UFW: allow `22`, `80`, `443` inbound; default deny incoming; enable
- [ ] Unattended security upgrades on
- [ ] Docker Engine 24+ and Compose v2 from [Docker's official apt repository](https://docs.docker.com/engine/install/ubuntu/); deploy user in the `docker` group
- [ ] `docker compose version` reports **v2**
- [ ] 2 GB swap file (MediaWiki / MariaDB spike margin)
- [ ] Docker log rotation: `/etc/docker/daemon.json` → `json-file`, `max-size: 10m`, `max-file: 3`; restart Docker
- [ ] Demo: `docker run --rm hello-world` exits 0

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow 22/tcp
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw enable
sudo ufw status
```

### 3.3 Clone (no Submodules)

```bash
sudo mkdir -p /opt/stagea
sudo chown "$USER:$USER" /opt/stagea
git clone <this-repo-url> /opt/stagea
cd /opt/stagea
```

**Do not** run `git submodule update --init`. Production does not build **Submodules**.

Confirm: `forum/`, `wiki/`, `blog/`, and `shop/` are not populated working trees.

### 3.4 Secrets

```bash
cd /opt/stagea
cp infra/.env.example infra/.env
chmod 600 infra/.env
```

Fill every key in `infra/.env` (inventory is `.env.example` — do not invent a second list). Generate unique values; never reuse across services:

```bash
openssl rand -base64 32
```

Set `ACME_EMAIL` to a real mailbox. Confirm `infra/.env` is gitignored (`git check-ignore -v infra/.env`) before the first deploy. Never commit it.

### 3.5 First TLS

DNS (§3.1) must resolve to this host **before** the first Caddy start. A failed ACME attempt can trip Let's Encrypt rate limits.

Optional: first issuance against the Let's Encrypt **staging** CA (comment in `infra/Caddyfile`), confirm a cert for each hostname, then switch to production and restart Caddy. After a successful issuance, the `caddy_data` volume holds the account key and certificates — do not delete it.

---

## 4. One-command deploy (EVERY TIME)

From the clone:

```bash
cd /opt/stagea && ./infra/deploy.sh
```

Idempotent. A second run against a healthy stack is a no-op.

| Flag | Effect |
| :--- | :--- |
| `--check` | Preflight only (`.env` present / permissions / required keys; Docker + Compose v2). Changes nothing. |
| `--skip-git-pull` | Skip `git pull --ff-only` (pinned rollback, or CI already synced the checkout). Still pulls images and reconciles the target. |
| `--module shell\|forum\|wiki\|blog\|auth\|parts\|shop\|caddy` | Deploy that module only (`--no-deps`). A Shell change does not recreate the other services. |
| `--with-db` | With `--module wiki\|blog\|auth\|parts`, bounce that module's database even if it is already healthy. |

Merges to `main` auto-deploy **only** the modules whose dedicated paths changed. That path, the GHCR image, and the GitHub secrets/vars are in **[ci-cd.md](./ci-cd.md)**. `infra/compose.yaml` edits do **not** auto-bounce the full stack.

**Escape hatch** (always sufficient; the wrapper is not load-bearing):

```bash
docker compose -f infra/compose.yaml --env-file infra/.env up -d
```

Expected public URLs after a healthy Phase 1 up:

| URL | What you should see |
| :--- | :--- |
| `https://stageastuff.com` | **Astro Shell** / **Shell Edge** |
| `https://forum.stageastuff.com` | NodeBB (wizard on first visit, then the forum) |
| `https://wiki.stageastuff.com` | MediaWiki (installer on first visit, then the wiki) |
| `https://blog.stageastuff.com` | Ghost (owner setup on first visit, then the blog) |
| `https://shop.stageastuff.com` | Saleor storefront (needs an external Saleor GraphQL API) |
| `https://auth.stageastuff.com` | Keycloak OIDC IdP (realm `stagea`; admin console at `/admin/`) |
| `https://parts.stageastuff.com` | Directus Parts API (admin console at `/admin/`) |
| `https://www.stageastuff.com` | Redirect → apex |
| `https://app.stageastuff.com` | Redirect → apex (if the `app` record exists) |

---

## 5. First-run wizards (ONE TIME)

After the first successful `up`. Humans only — not part of `deploy.sh`.

### 5.1 NodeBB

1. Open `https://forum.stageastuff.com`.
2. Complete the admin setup wizard.
3. Redis host **`forum-redis`** (Compose service name, not `localhost`), port `6379`, password from `FORUM_REDIS_PASSWORD` in `infra/.env`.
4. Public URL: `https://forum.stageastuff.com`.
5. Finish so config lands in the `forum_data` volume. Later `up` must skip the wizard.
6. Enable guest search for the Shell's federated search (NodeBB > Manage > Privileges > Global: grant `search:content`, `search:users`, and `search:tags` to `guests`; the coolploy stacks have this set). Without it, `/api/search` returns `401 not-authorised` to the Shell.

### 5.2 MediaWiki

1. Open `https://wiki.stageastuff.com`.
2. Run the web installer. Database host **`wiki-db`**; name / user / password from `infra/.env`.
3. Download the generated `LocalSettings.php` to the host (e.g. `/tmp/LocalSettings.php`).
4. Persist it into the `wiki_config` volume at `/persist` (the wiki entrypoint copies that file into the docroot on start — do not `cp` onto `/var/www/html/LocalSettings.php` or a restart will lose it):

```bash
cd /opt/stagea
docker compose -f infra/compose.yaml --env-file infra/.env cp /tmp/LocalSettings.php wiki:/persist/LocalSettings.php
docker compose -f infra/compose.yaml --env-file infra/.env restart wiki
```

5. Reload `https://wiki.stageastuff.com` — you should get the wiki, not the installer. Do **not** commit `LocalSettings.php`.

### 5.3 Ghost (blog)

1. Open `https://blog.stageastuff.com/ghost/` and create the owner account.
2. In Ghost admin: Settings → Integrations → custom integration → create a Content API key.
3. Put the key in `infra/.env` as `GHOST_CONTENT_API_KEY`, then redeploy the Shell. Ghost 6's Content API key is the 26-character secret value (the `?key=` value that returns `/ghost/api/content/posts/` 200), not an `id:secret` pair:

```bash
./infra/deploy.sh --skip-git-pull --module shell
```

4. Mail is stub-disabled in Compose (`mail__transport=stub`, staff device verification off). Configure SMTP later if you want password resets and email delivery; full detail is in [LAUNCH_GUIDE.md](./LAUNCH_GUIDE.md).

### 5.4 Keycloak (auth)

1. `AUTH_DB_*` and `AUTH_ADMIN_*` in `infra/.env` bootstrap the stack; no web installer is required. First boot imports `services/auth/realm-stagea.json` (realm `stagea`, clients, roles, groups, and the `groups` mapper).
2. Open `https://auth.stageastuff.com/admin/` and sign in with `AUTH_ADMIN_USERNAME` / `AUTH_ADMIN_PASSWORD` (master realm).
3. Create realm users and assign groups; retrieve the confidential client secrets in Clients → Credentials and store them in the vault. Realm edits after first boot live in Keycloak, not the JSON seed. On coolploy, both realms have an `admin` user in `global-admins` with realm role `global-admin`, group→role mappings for the admin/editor groups, and the confidential client secrets saved in the Vaultwarden sub-app credentials items.
4. Per-service OIDC login migration is still an operator/slice-11 follow-up; details are in [services_setup.md §5](./services_setup.md#5-keycloak-sso-servicesauth).

### 5.5 Directus (parts)

1. `PARTS_*` in `infra/.env` bootstraps the schema and the first admin user on first boot; no web wizard is required.
2. Open `https://parts.stageastuff.com/admin/` and sign in with `PARTS_ADMIN_EMAIL` / `PARTS_ADMIN_PASSWORD`.
3. Create the parts collections, roles, and API tokens used by the Shell/catalog. Uploads live in `parts_uploads`; details are in [services_setup.md §6](./services_setup.md#6-directus-parts-api-servicesparts-api). On coolploy, both stacks have a starter `parts` collection, a read-only `Catalog Reader` policy/role with `read` permission on `parts`, and a `shell@stageastuff.com` API user whose static token is `directus_token` in the Vaultwarden credentials item.

### 5.6 Shop (storefront)

1. No first-run wizard; the storefront only needs the external Saleor GraphQL endpoint and active channel configured by `NEXT_PUBLIC_SALEOR_API_URL`, `NEXT_PUBLIC_DEFAULT_CHANNEL`, and `NEXT_PUBLIC_STOREFRONT_URL`.
2. `infra/shop.Dockerfile` applies the Next.js 16.4 `partialPrefetching` workaround; CI publishes the image, or build it manually on a host with the `shop/` submodule checked out and set `SHOP_IMAGE` to that tag.
3. Verify `https://shop.stageastuff.com/` redirects to the configured channel and returns a complete response.

---

## 6. Verify

```bash
curl -I https://stageastuff.com/healthz
curl -I https://forum.stageastuff.com
curl -I https://wiki.stageastuff.com
curl -I https://blog.stageastuff.com
curl -I https://shop.stageastuff.com
curl -I https://auth.stageastuff.com
curl -I https://parts.stageastuff.com
curl -I https://www.stageastuff.com
curl -I https://app.stageastuff.com   # skip if no app record
```

- [ ] Apex `/healthz` is HTTPS and succeeds (the **Astro Shell** health probe)
- [ ] Forum, wiki, and blog return HTTPS (valid cert; not the Caddy or ACME error page)
- [ ] Shop, auth, and parts return HTTPS; `auth` discovery advertises issuer `https://auth.stageastuff.com/realms/stagea`, and `parts` `/server/ping` returns `pong`
- [ ] `www` (and `app` if present) redirect to the apex
- [ ] `http://` on those hosts redirects to `https://`

---

## 7. Day-2 notes

**Backups** are [slice 7](./cards/slice_07_backup_loop.md), not this runbook. Nightly encrypted offsite dumps and the restore drill live in [production_plan.md §8](./production_plan.md#8-backup-and-restore-minimum). Do not treat a running stack as backed up until that slice is live.

**Never** `docker compose down -v`. The `-v` flag deletes named volumes (forum posts, wiki revisions, `LocalSettings.php`, TLS material). Use `down` alone, or `stop`.

**Never** build **Submodules** on the host and never `git submodule update --init`. Production runs official images for NodeBB, MediaWiki, Ghost, Keycloak, Directus, and their databases. The **Astro Shell** is built from `shell/` on the host (or pulled from GHCR); the **Shop** image is published by CI from the pinned `shop/` submodule using the repo-tracked `infra/shop.Dockerfile`, and can be built manually on a host only when that submodule is checked out.

**Phase 3 is wired in.** Keycloak, Directus, and the storefront are part of `infra/compose.yaml` and `./infra/deploy.sh`; Saleor remains external. Complete the first-run steps (§5.4–§5.6) and treat per-service OIDC login migration as its own follow-up per the [plan](./production_plan.md#7-vertical-slices).

**CI/CD.** After go-live, set the deploy secrets/vars in [ci-cd.md](./ci-cd.md) so a Shell merge pulls `ghcr.io/heff0/stagea-shell:<sha>` and restarts only `shell`.

---

## 8. Troubleshooting

| Symptom | Likely cause | What to do |
| :--- | :--- | :--- |
| ACME / certificate failure | DNS not propagated, or Caddy started before the `A` records pointed here | `dig +short` every hostname; wait; then `./infra/deploy.sh` again. Optional: staging CA first (§3.5). |
| Bind error on `80` / `443` | Something else on the host claimed those ports | Only Caddy binds host ports. `sudo ss -lntp \| grep -E ':80\|:443'` and stop the other process. |
| `deploy.sh` refuses to start | `infra/.env` missing, world-readable, or a required key empty | `ls -l infra/.env` must be `600`. Compare keys to `infra/.env.example`. `--check` validates without changing anything. |
| Unhealthy service | App or dependency failed after `up` | `docker compose -f infra/compose.yaml --env-file infra/.env ps` then `docker compose -f infra/compose.yaml logs -f <service>` (`caddy`, `shell`, `forum`, `forum-redis`, `wiki`, `wiki-db`, `blog`, `blog-db`, `shop`, `auth`, `auth-db`, `parts`, `parts-db`). |

---

## Related

* [From-Zero Install Guides](../install-guides.md) — index if you have not cloned yet (this runbook is Path A)
* [Architecture Map](../architecture.md) — request path and remaining gaps
* [Per-module CI/CD](./ci-cd.md) — path filters, GHCR, SSH secrets, rollback
* [Production Deployment Plan](./production_plan.md) — plan of record
* [Production Go-Live Sprint Cards](./cards/README.md) — slice PRDs
* [Blog node launch guide](./LAUNCH_GUIDE.md) — slice 9 operator steps after Phase 1
* [Development Stack Deployment Guide](./README.md) — local dev only
* [Platform Master Site-Plan](../site-plan.md) — subdomain map SSOT
* [Documentation Guide](../DOCUMENTATION_GUIDE.md) — glossary and SSOT rule
