# `shell/`

End-user-facing Stagea Stuff community shell at `stageastuff.com` (apex). Per `docs/site-plan.md` §5, the shell owns:

- **Landing page** (this scaffold's `/`).
- **Global header / navbar** linking to every Stagea service.
- **Search** across forum / wiki / blog (shop search waits for the Saleor shop).
- **Account hub** — currently an account status/coming-soon page; unified OIDC sign-in with the `auth/` Keycloak service is Phase 3.

## Stack

| Layer | Choice |
| --- | --- |
| Framework | Astro 7 (SSR via `@astrojs/node`, `mode: standalone`) |
| Language | TypeScript (`astro/tsconfigs/strict`) |
| Styling | Tailwind 4 via `@tailwindcss/vite` |
| Package manager | pnpm 10 (Corepack) |
| Node | 20 LTS or newer |

The Astro `node` adapter is in place so `/search` and future `/api/*` routes can run server logic. `/search` progressively fetches the same SSR page in-place when JavaScript is available and falls back to a normal form submit. The production server runs through `server.mjs`, which drains in-flight connections on `SIGTERM`/`SIGINT` before exiting. Static pages still pre-render where useful — add `export const prerender = true;` to any page that doesn't need request-time data.

## What's in this scaffold

```/dev/null/layout.txt#L1-15
shell/
├── astro.config.mjs        # SSR + Tailwind + prefetch + env schema
├── server.mjs              # graceful SIGTERM/SIGINT wrapper for standalone output
├── package.json            # @stagea/shell, pnpm scripts
├── tsconfig.json           # extends astro/strict, ~/ path alias
├── .env.example            # documented env contract
├── public/
│   └── favicon.svg
└── src/
    ├── env.d.ts
    ├── styles/global.css   # Tailwind 4 entry + Stagea @theme tokens
    ├── components/
    │   └── Header.astro    # sticky global navbar (every page)
    ├── layouts/
    │   └── Layout.astro    # html/head/body/footer wrapper
    └── pages/
        ├── index.astro     # landing page (hero + service cards)
        ├── search.astro    # search across forum / wiki / blog
        ├── account.astro   # account status / coming-soon hub
        └── healthz.ts      # liveness endpoint
```

## Routes

| Path | State | Description |
| --- | --- | --- |
| `/` | live | Hero + cards for forum / wiki / blog |
| `/search` | live | Searches forum / wiki / blog (shop search deferred) |
| `/account` | coming soon | Account hub; per-service accounts for now, unified sign-in is Phase 3 |
| `/admin` | redirect | Redirects to `/` until the identity layer lands |
| `/account/dashboard` | redirect | Redirects to `/account` until unified sign-in lands |

The navbar links forum / wiki / blog via the production env URLs (`FORUM_URL`, `WIKI_URL`, `BLOG_URL`). Shop and Keycloak are deferred to Phase 3 for the community-core soft launch.

## Running it

```/dev/null/dev.sh#L1-3
cd shell
pnpm install
pnpm dev        # http://localhost:4321/
```

Other scripts:

- `pnpm build` — produce `dist/server/entry.mjs` + `dist/client/`.
- `pnpm start` — `node ./server.mjs` (graceful wrapper around the standalone Node server).
- `pnpm preview` — run the build locally without `node` directly.
- `pnpm check` — `astro check` (type-check `.astro` + `.ts`).

## Planned: turning this into a real submodule

Right now `shell/` is a regular folder committed inside the parent monorepo. When the codebase is stable enough to extract:

1. `cd shell && git init && git add . && git commit -m "init"`
2. Create a `github.com/heff0/stagea-shell` repo, set it as `origin`, push `main`.
3. Back in the parent repo: `git rm -r --cached shell && git submodule add https://github.com/heff0/stagea-shell.git shell`.

At that point `shell/` joins `forum/`, `wiki/`, `blog/`, `shop/` as a tracked submodule with a pinned commit.
