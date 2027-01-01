# Stagea — Nissan Stagea Community Monorepo

A single-repository bundle of the web services that power the Stagea community platform: a forum, a wiki, a blog, a storefront, an identity provider, and a parts catalogue. Forum, wiki, blog, and shop are upstream projects pinned here as Git submodules; the Astro Shell, Keycloak realm setup, and Directus parts API live in this repo. Everything is wired together by shared infra and kept consistent by the `.cursor/skills/` toolkit.

Starting from nothing: **[docs/install-guides.md](docs/install-guides.md)**. Picture of the running system: **[docs/architecture.md](docs/architecture.md)**. Canonical host map: **[docs/site-plan.md](docs/site-plan.md#2-subdomain-map)**.

Public domains this repo targets (apex is the **Astro Shell** / **Shell Edge**; `www` and `app` redirect to apex in production):

| Subdomain | Service | Upstream | Status in repo |
| --- | --- | --- | --- |
| `stageastuff.com` (apex) | Astro Shell / Shell Edge | local (`shell/`) | Active in `shell/`. Production Compose serves the apex. |
| `forum.stageastuff.com` | NodeBB (Node.js + Redis/Mongo/Postgres) | `github.com/NodeBB/NodeBB` | Submodule at `forum/` (tracks `master`, pinned to `e10be67`) |
| `wiki.stageastuff.com` | MediaWiki (PHP) | `github.com/wikimedia/mediawiki` | Submodule at `wiki/` (tracks `master`, pinned to `b38fec3`) |
| `blog.stageastuff.com` | Ghost (Node.js, pnpm + Nx monorepo) | `github.com/TryGhost/Ghost` | Submodule at `blog/` (tracks `main`, pinned to `9f8def4`) |
| `shop.stageastuff.com` | Saleor Storefront "Paper" (Next.js 16 + GraphQL) | `github.com/saleor/storefront` | Submodule at `shop/` (tracks `main`, pinned to `f3c758aa`). Production Compose builds `infra/shop.Dockerfile` from it — external Saleor API. |
| `auth.stageastuff.com` | Keycloak OIDC IdP | `github.com/keycloak/keycloak` | Implemented: official Keycloak 26.8.4 in Production Compose + realm seed `services/auth/realm-stagea.json`; local stack in `services/auth/`. OIDC login migration pending. |
| `parts.stageastuff.com` | Directus Parts API | `github.com/directus/directus` | Implemented: official Directus 12.8.0 in Production Compose; local stack in `services/parts-api/`; collections/roles pending. |

## Table of Contents

- [From zero (install guides)](docs/install-guides.md)
- [Architecture](docs/architecture.md)
- [Repository Layout](#repository-layout)
- [What Actually Exists Today](#what-actually-exists-today)
- [Cursor Skills](#cursor-skills)
- [Prerequisites](#prerequisites)
- [Clone & Initialise](#clone--initialise)
- [Running Each App Locally](#running-each-app-locally)
- [Updating a Submodule](#updating-a-submodule)
- [Identity and Commerce (Phase 3)](#identity-and-commerce-phase-3)
- [Docs](#docs)
- [Contributing](#contributing)
- [Licensing](#licensing)

## Repository Layout

```/dev/null/layout.txt#L1-19
stagea-stuff/
├── .cursor/skills/         # Enabled Cursor/Zed skills (caveman, compress, stagea-monorepo, …)
├── .gitmodules             # Declares forum, wiki, blog, and shop submodules
├── README.md
├── CONTRIBUTING.md
├── skills-lock.json        # Pinned content hashes for the caveman skill set
├── auth/                   # Keycloak OIDC IdP notes + links (config in services/auth/)
├── blog/                   # Submodule → TryGhost/Ghost (main, pinned to 9f8def4)
├── docs/                   # Project planning, ADRs, per-app setup notes
├── forum/                  # Submodule → NodeBB/NodeBB (master, pinned to e10be67)
├── infra/                  # Production compose + Caddy + deploy.sh; local Ghost wrappers (see infra/README.md)
├── packages/               # (empty) reserved for shared TS packages (ui, auth-client, …)
├── parts/                  # Directus Parts API notes + links (config in services/parts-api/)
├── services/               # Local dev compose + realm seed for auth/ and parts-api/
├── shell/                  # Astro 7 + Tailwind 4 SSR app: landing, federated search, auth work in progress
├── shop/                   # Submodule → saleor/storefront (main, pinned to f3c758aa)
└── wiki/                   # Submodule → wikimedia/mediawiki (master, pinned to b38fec3)
```

## What Actually Exists Today

- **Astro Shell (`shell/`)** — In-house Astro 7 + Tailwind 4 SSR app. Production serves it on the apex via `infra/compose.yaml`. See [`shell/README.md`](shell/README.md).
- **Forum (`forum/`)** — NodeBB submodule at `master`/`e10be67`. Ships `Dockerfile`, `dev.Dockerfile`, and three compose files (`docker-compose.yml`, `docker-compose-pgsql.yml`, `docker-compose-redis.yml`). Entry point is `./nodebb` (CLI wrapper around `app.js`).
- **Wiki (`wiki/`)** — MediaWiki submodule at `master`/`b38fec3`. Includes `docker-compose.yml`, `composer.json`, and the `mw-config/` web installer. `LocalSettings.php` is intentionally absent until you run the installer.
- **Blog (`blog/`)** — Ghost monorepo submodule at `main`/`9f8def4`, managed with `pnpm@10.33.0` and Nx 22. Dev stack is driven by `compose.dev.yaml` plus opt-in overlays (`compose.dev.sqlite.yaml`, `compose.dev.mailgun.yaml`, `compose.dev.analytics.yaml`, `compose.dev.storage.yaml`). Ghost itself has inner submodules, which `pnpm setup` initialises.
- **Shop (`shop/`)** — Saleor storefront submodule at `main`/`f3c758aa`. Next.js 16 + React 19 + urql + Tailwind. Contents are only present after `git submodule update --init --recursive`. Production uses `infra/shop.Dockerfile` from the pinned tree and an external Saleor GraphQL API.
- **Auth (`auth/`, `services/auth/`)** — Keycloak realm bootstrap (`realm-stagea.json`), local dev compose, and runbook. Production runs `auth` + `auth-db` from `infra/compose.yaml` at `auth.stageastuff.com`.
- **Parts (`parts/`, `services/parts-api/`)** — Directus Parts API runbook and local dev compose. Production runs `parts` + `parts-db` from `infra/compose.yaml` at `parts.stageastuff.com`.
- **Infra (`infra/`)** — Production Compose: `compose.yaml`, `Caddyfile`, `deploy.sh`, `.env.example`, plus the coolploy override (`compose.coolploy.yaml`, `Caddyfile.coolploy`, `deploy-coolploy.sh`). Local Ghost wrappers (`blog-dev.sh`, `blog.override.yaml`) and `homepage/` still live here. See [`infra/README.md`](infra/README.md).
- **Docs (`docs/`)** — From-zero hub [`install-guides.md`](docs/install-guides.md), architecture map [`architecture.md`](docs/architecture.md), `site-plan.md`, `shop-setup.md`, `app_test_plan.md`, `wiki_options.md`, and a wiki-specific `CONTRIBUTING.md`.
- **Skills (`.cursor/skills/`)** — Six skills, all activated via `ENABLED` marker files (see below).

Empty reserved directory: `packages/`. `auth/`, `parts/`, and `services/` now hold the Phase 3 Keycloak/Directus bootstrap and local dev config; `infra/` holds the production stack.

## Cursor Skills

The `.cursor/skills/` directory ships six skills. Each is activated by the presence of an empty `ENABLED` file alongside its `SKILL.md`, as required by the `zed-caveman` skill. Hashes for the caveman-family skills are pinned in `skills-lock.json`.

| Skill | Trigger | What it does |
| --- | --- | --- |
| `caveman` | `/caveman`, "caveman mode", "be brief" | Ultra-compressed responses (~75% fewer tokens) at `lite`/`full`/`ultra`/`wenyan-*` intensities. |
| `caveman-commit` | `/commit`, "write a commit" | Conventional Commits subject ≤50 chars, body only when "why" is non-obvious, no AI attribution. |
| `caveman-review` | `/review`, "review this PR" | One-line PR comments in `L<line>: <problem>. <fix>.` form with `🔴 bug`/`🟡 risk`/`🔵 nit`/`❓ q` severity prefixes. |
| `compress` | `/caveman:compress <file>` | Rewrites `CLAUDE.md`/docs in caveman form, keeps code/URLs/paths verbatim, writes backup to `FILE.original.md`. Requires Python 3.10+. |
| `stagea-monorepo` | Any monorepo/layout question | Enforces that all Stagea work stays under `/Users/Shared/dev/stagea-stuff/`; new apps → `apps/<name>/`, shared code → `packages/<name>/`, planning → `docs/`. |
| `zed-caveman` | `/zed-caveman` | Same compression rules as `caveman`, scoped to Zed Agent. Requires an `ENABLED` flag file next to its `SKILL.md`. |

All six skills are currently enabled:

```/dev/null/enabled.txt#L1-6
.cursor/skills/caveman/ENABLED
.cursor/skills/caveman-commit/ENABLED
.cursor/skills/caveman-review/ENABLED
.cursor/skills/compress/ENABLED
.cursor/skills/stagea-monorepo/ENABLED
.cursor/skills/zed-caveman/ENABLED
```

## Prerequisites

Each submodule app brings its own toolchain. Install what you need for the services you intend to run:

- **Git** ≥ 2.30 (required; submodule flow assumes `--recurse-submodules`).
- **Docker Engine** ≥ 24 with Compose v2 (used by `forum/`, `wiki/`, `blog/`, and production `infra/compose.yaml`).
- **Node.js** ≥ 20 LTS — NodeBB requires Node 20+; Ghost and the Saleor storefront are built against Node 20/22.
- **pnpm** 10.33.0 — enforced by `blog/`; also used by `shop/`. `corepack enable` is the easiest install.
- **PHP** 8.1+ and **Composer** — only if running the wiki without Docker.
- **MongoDB 5+ or Redis 7.2+** — required by NodeBB (pick one as primary store); PostgreSQL is also supported.
- **MySQL 8 / MariaDB 10.6** — required by Ghost in non-sqlite mode, and by MediaWiki.
- **Python 3.10+** — only needed to run the `compress` skill locally.

## Clone & Initialise

Local development clones **Submodules**. Production hosts must not — see [docs/install-guides.md](docs/install-guides.md).

```/dev/null/clone.sh#L1-5
git clone --recurse-submodules https://github.com/heff0/stagea-stuff.git stagea-stuff
cd stagea-stuff

# If you forgot --recurse-submodules:
git submodule update --init --recursive
```

After init, verify all four submodules are populated and at the pinned commits:

```/dev/null/verify.sh#L1-6
git submodule status
# 9f8def4367a6f375ccf83791497f7319c0f233b2 blog
# e10be67aceaec0581fd130c6ef7b5e2f1e7f64f2 forum
# f3c758aa593c2f92ddb79a2dfcf2a053ed4fe682 shop
# b38fec3c56191dfbb0a3d2e06edd5c53fe6cc816 wiki
```

A leading `-` on any line means that submodule hasn't been initialised; a leading `+` means its working tree has moved ahead of the pinned commit.

## Local Hub

Once some or all of the services below are running, `infra/homepage/` provides a single landing page at <http://localhost:8090/> with a navbar linking to every UI (forum, wiki, blog, shop, admin panels, mailpit, Jaeger). It's a static `nginx:alpine` container with one bind-mounted HTML file — no build step.

```/dev/null/hub.sh#L1-2
cd infra/homepage && docker compose up -d
# open http://localhost:8090/
```

## Running Each App Locally

### Forum — NodeBB (`forum/`)

```/dev/null/forum.sh#L1-4
cd forum
docker compose up      # brings up NodeBB + default datastore
# or, native setup:
./nodebb setup && ./nodebb start   # default port 4567
```

Pick one of `docker-compose.yml`, `docker-compose-redis.yml`, or `docker-compose-pgsql.yml` depending on your chosen datastore. Full NodeBB docs: <https://docs.nodebb.org>.

### Wiki — MediaWiki (`wiki/`)

```/dev/null/wiki.sh#L1-9
cd wiki
# Required: tell the compose stack which host UID/GID owns the bind-mounted source.
# Match these to `id -u` / `id -g` on your machine.
printf 'MW_DOCKER_UID=%s\nMW_DOCKER_GID=%s\n' "$(id -u)" "$(id -g)" > .env
docker compose up -d
# First boot returns HTTP 500 "Installing some dependencies is required."
# Fix once by installing PHP deps inside the container:
docker exec -w /var/www/html/w wiki-mediawiki-1 composer install --no-dev --no-interaction
# Then open http://localhost:8080/w/mw-config/index.php to run the installer.
```

Complete the browser installer to generate `LocalSettings.php`, then restart the container. See `docs/wiki_options.md` for the recommended extension set (`VisualEditor`, `Cite`, `ParserFunctions`, `Page Forms`, `SyntaxHighlight_GeSHi`). Full per-app procedure in `docs/app_test_plan.md` §2.2.

### Blog — Ghost (`blog/`)

```/dev/null/blog.sh#L1-4
cd blog && git submodule update --init --recursive   # pulls Casper + Source themes (first time only)
pnpm install --frozen-lockfile                       # installs host workspace (Nx, etc.)
./infra/blog-dev.sh                                  # foreground; brings up the full dev stack
# site: http://localhost:2368/   admin: http://localhost:2368/ghost/   mailpit: http://localhost:18025/
```

`infra/blog-dev.sh` is a thin wrapper around `pnpm nx run ghost-monorepo:docker:dev` that applies `infra/blog.override.yaml`. The override unexposes Ghost's Redis (still reachable inside the Docker network) and shifts Ghost's mailpit to host ports `11025` (SMTP), `18025`/`18026` (web UI) so Ghost can run alongside the saleor-platform stack without conflicts. Pass a variant as the first arg for the non-default stacks: `./infra/blog-dev.sh dev` (MySQL), `dev:mailgun`, `dev:analytics`, `dev:storage`.

If you run `pnpm dev:sqlite` directly (bypassing the wrapper) you'll need to stop `saleor-platform-cache-1` and `saleor-platform-mailpit-1` first, because Ghost upstream's compose binds 6379/1025/8025 on the host.

### Shell — Stagea landing (`shell/`)

```/dev/null/shell.sh#L1-3
cd shell
pnpm install --frozen-lockfile
pnpm dev               # http://localhost:4321/
```

In-house Astro 7 + Tailwind 4 SSR app. Routes today: `/` (landing + service cards), `/search` (federated search with progressive AJAX), `/account` (placeholder pending OIDC login migration). The global navbar in `src/components/Header.astro` links forum / wiki / blog / shop at their `localhost:<port>` URLs and is rendered by every page. Full setup notes in `shell/README.md`.

### Shop — Saleor Storefront (`shop/`)

```/dev/null/shop.sh#L1-9
cd shop
cat > .env <<EOF
NEXT_PUBLIC_SALEOR_API_URL=http://localhost:8000/graphql/
NEXT_PUBLIC_STOREFRONT_URL=http://localhost:3000
NEXT_PUBLIC_DEFAULT_CHANNEL=default-channel
EOF
pnpm install --frozen-lockfile
pnpm dev               # http://localhost:3000 (falls back to 3001 if taken)
```

`shop/` runs against an external Saleor GraphQL endpoint; there is no Saleor backend in this monorepo. The easy path is `git clone https://github.com/saleor/saleor-platform && cd saleor-platform && docker compose up -d`, which exposes the GraphQL API at `http://localhost:8000/graphql/` with a seeded `default-channel`. Full setup notes in `docs/shop-setup.md` and `docs/app_test_plan.md` §2.4.

## Updating a Submodule

To bump a service to a newer upstream revision, do it in its own commit so the monorepo's history makes the version change easy to read:

```/dev/null/bump.sh#L1-7
cd <forum|wiki|blog|shop>
git fetch origin
git checkout <branch-or-tag>          # e.g. main, master, v4.11.0
git pull --ff-only
cd ..
git add <forum|wiki|blog|shop>
git commit -m "chore(<name>): bump submodule to <upstream>@<short-sha>"
```

The same pattern documented in `docs/shop-setup.md` §2.3 applies to all four submodules. Include the upstream commit range in the PR body.

## Identity and Commerce (Phase 3)

The Phase 3 infrastructure is wired into `infra/compose.yaml`, `infra/Caddyfile`, `infra/.env.example`, `infra/deploy.sh`, backups, and CI:

- `auth/` + `services/auth/` — Keycloak 26.8.4 (official image) with the `stagea` realm bootstrap seed and a local dev compose. Production host: `auth.stageastuff.com`.
- `parts/` + `services/parts-api/` — Directus 12.8.0 (official image) with a local dev compose. Production host: `parts.stageastuff.com`.
- `shop/` + `infra/shop.Dockerfile` — pinned Saleor storefront built by CI/GHCR and talking to an external Saleor GraphQL API. Production host: `shop.stageastuff.com`.
- `packages/` — still **empty**; reserved for shared TypeScript packages (`ui`, `auth-client`, `api-client`, `config`) consumed by the Astro shell and adapters.

Operator first-run steps are in [`docs/deployment/GO_LIVE.md`](docs/deployment/GO_LIVE.md) §5.4–§5.6 and [`infra/README.md`](infra/README.md). Per-service OIDC login migration remains a follow-up. Opening a PR that populates `packages/` should also update `docs/site-plan.md` to reflect reality.

## Docs

- [`docs/install-guides.md`](docs/install-guides.md) — From-zero hub: production go-live vs local clone, module index.
- [`docs/architecture.md`](docs/architecture.md) — Request path, what we build vs official images, remaining gaps.
- [`docs/site-plan.md`](docs/site-plan.md) — Target architecture SSOT: subdomains, identity layer, monorepo structure, shell.
- [`docs/deployment/GO_LIVE.md`](docs/deployment/GO_LIVE.md) — Production operator runbook (`./infra/deploy.sh`).
- [`docs/app_test_plan.md`](docs/app_test_plan.md) — Per-app smoke-test procedures (directory verification, install, build).
- [`docs/shop-setup.md`](docs/shop-setup.md) — Saleor storefront submodule workflow and env vars.
- [`docs/wiki_options.md`](docs/wiki_options.md) — MediaWiki extension picks and custom-plugin proposals.
- [`docs/CONTRIBUTING.md`](docs/CONTRIBUTING.md) — Contribution rules specific to the MediaWiki instance.
- [`infra/README.md`](infra/README.md) — Production Compose, `deploy.sh`, and local Ghost wrappers.
- [`shell/README.md`](shell/README.md) — Astro Shell: stack choices, routes, future-extraction plan.

## Contributing

Repo-wide contribution rules are in [`CONTRIBUTING.md`](CONTRIBUTING.md). Wiki-content rules are in [`docs/CONTRIBUTING.md`](docs/CONTRIBUTING.md). All new work must stay inside this repo (see the `stagea-monorepo` skill).

## Licensing

Each submoduled upstream keeps its own license:

- NodeBB — GPL-3.0 (`forum/LICENSE`)
- MediaWiki — GPL-2.0-or-later (`wiki/COPYING`)
- Ghost — MIT (`blog/LICENSE`)
- Saleor Storefront — see `shop/LICENSE`

The Stagea-specific glue (docs, skills, `infra/`, `shell/`) has no repo-level license file yet. Add one before any public release.
