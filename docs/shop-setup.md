# Shop — Saleor Storefront (`shop/`)

The webstore frontend for `shop.stageastuff.com` lives in the `shop/` directory. It is the official [Saleor storefront "Paper"](https://github.com/saleor/storefront) integrated as a **Git submodule**, so upstream history stays tied to `github.com/saleor/storefront` while this repo tracks a pinned commit.

As of this writing, the pinned commit is `f3c758aa593c2f92ddb79a2dfcf2a053ed4fe682` on the upstream `main` branch. The stack is Next.js 16, React 19, urql 4, Tailwind 3, and `@saleor/auth-sdk` 1.0.

## 1. Submodule Registration

- Path: `shop/`
- URL: `https://github.com/saleor/storefront.git`
- Declaration: the repo-root `.gitmodules` contains:

```/dev/null/gitmodules.ini#L1-3
[submodule "shop"]
	path = shop
	url = https://github.com/saleor/storefront.git
```

After cloning this monorepo without `--recurse-submodules`, the `shop/` folder will be a stub until you initialise submodules (next section).

## 2. Working With the Submodule

### 2.1 Clone With Submodules

```/dev/null/clone.sh#L1-2
git clone --recurse-submodules <repository-url> stagea-stuff
```

If you already cloned without submodules:

```/dev/null/init-submodules.sh#L1-1
git submodule update --init --recursive
```

### 2.2 Verify the Submodule

```/dev/null/verify.sh#L1-3
git submodule status shop
# Expected: f3c758aa593c2f92ddb79a2dfcf2a053ed4fe682 shop (heads/main)
# A leading '-' means not initialised; a leading '+' means local commits ahead of the pin.
```

### 2.3 Bump to a Newer Upstream Revision

```/dev/null/bump.sh#L1-7
cd shop
git fetch origin
git checkout main
git pull --ff-only
cd ..
git add shop
git commit -m "chore(shop): bump submodule to saleor/storefront@<short-sha>"
```

If you want to track a tag or a maintenance branch instead of `main`, check that out in `shop/` before committing — the monorepo records whatever commit is currently checked out in the submodule, not a branch name.

## 3. Local Development

Required tools: Node.js 20 LTS and pnpm 10 (via `corepack enable`).

### 3.1 Backend prerequisite

`shop/` is a frontend only — it requires a Saleor GraphQL API to talk to. Two supported options:

- **Local `saleor-platform`** (recommended for development): a separate compose stack from `github.com/saleor/saleor-platform` that runs Saleor 3.x with seed data. Expose it on `http://localhost:8000/graphql/`:

  ```/dev/null/saleor-platform.sh#L1-3
  git clone https://github.com/saleor/saleor-platform.git
  cd saleor-platform
  docker compose up -d
  ```

  Confirm it's healthy: `curl -s -X POST http://localhost:8000/graphql/ -H 'Content-Type: application/json' -d '{"query":"{ shop { name } }"}'` should return `{"data":{"shop":{"name":"Saleor e-commerce"}}}`.

- **Cloud Saleor** at `https://<your-instance>.saleor.cloud/graphql/`. Use the URL exactly as it appears in the dashboard, including the trailing slash.

### 3.2 Storefront dev server

```/dev/null/dev.sh#L1-5
cd shop
cp .env.example .env        # then edit .env (see next section)
pnpm install                # runs `pnpm run generate:all` via the predev hook
pnpm dev                    # default port: http://localhost:3000
```

Verification:

- The dev-server log shows `POST http://<your-saleor>/graphql/ 200` requests on each page load — confirms the storefront is querying the configured backend.
- `curl -fsSL http://localhost:3000/` returns HTTP 200 with `<title>ACME Storefront, powered by Saleor &amp; Next.js | Saleor Store</title>`.
- The root path 307-redirects to `/<NEXT_PUBLIC_DEFAULT_CHANNEL>`.

Other useful scripts defined in `shop/package.json`:

- `pnpm dev:webpack` — same as `pnpm dev` (webpack dev server).
- `pnpm dev:turbopack` — run Next's Turbopack dev server.
- `pnpm generate:all` — regenerate GraphQL types (`generate` + `generate:checkout`).
- `pnpm test` / `pnpm test:run` — Vitest.
- `pnpm lint` / `pnpm lint:fix` — ESLint.
- `pnpm knip` — unused-code check.

## 4. Required Environment Variables

Configure in `shop/.env`. The storefront does not ship its own Saleor backend — it talks to an external Saleor GraphQL endpoint.

| Variable | Required | Purpose |
| --- | --- | --- |
| `NEXT_PUBLIC_SALEOR_API_URL` | yes | Saleor GraphQL endpoint. Include the trailing slash exactly as in `.env.example`. |
| `NEXT_PUBLIC_DEFAULT_CHANNEL` | yes | Channel slug from Saleor Dashboard → Configuration → Channels. The upstream `saleor-platform` seeds a channel with slug `default-channel`. |
| `NEXT_PUBLIC_STOREFRONT_URL` | yes for prod | Public URL of this storefront, e.g. `https://shop.stageastuff.com`. Used for canonical URLs, sitemaps, and OG tags. |

Optional variables for webhooks, multi-channel builds, and Saleor Apps are documented in the upstream `shop/README.md` and the comments in `shop/.env.example`. Do not commit a populated `.env` file.

## 5. Production Deployment Notes

- Build with `pnpm build` and serve with `pnpm start`; point nginx at port 3000 and terminate TLS at the edge.
- The `predev`/`prebuild` hooks run `pnpm run generate:all`. If you are vendoring the build output into a container, make sure `.graphqlrc.ts` and the `src/**/*.graphql` files are present at build time, otherwise codegen will fail.
- `sharp` is listed under `pnpm.onlyBuiltDependencies` upstream in `blog/`; for `shop/` it is a direct dependency and must be installed on the deployment target's architecture (set `SHARP_IGNORE_GLOBAL_LIBVIPS=1` if you hit libvips mismatches).

## 6. Known Constraints

- `shop/` must not be edited and committed back into the Stagea monorepo. Upstream changes happen in `saleor/storefront`; this repo only records the pinned commit.
- Production builds use the repo-tracked `infra/shop.Dockerfile` (context `shop/`) so build-time workarounds such as the Next.js 16.4 `partialPrefetching: false` patch stay outside the submodule. Locally you can build it with `docker build -f infra/shop.Dockerfile -t stagea-shop:local shop`.
- Local `shop/` patches can live in `packages/shop-adapter/` (planned, not yet scaffolded) so the submodule pointer stays clean.

## 7. StageaStuff Storefront Configuration

This section records the StageaStuff-specific setup applied to production on the shared Saleor instance (`https://shop.heff.industries/graphql/`, channel `stageastuff`). No Saleor containers or Saleor code live in this repo.

### 7.1 Branding and policy links

The upstream `shop/` submodule is left clean. `infra/shop.Dockerfile` applies the StageaStuff brand at image build time:

- brand constants in `src/config/brand.ts` (`StageaStuff`, title template, tagline, description, organization name)
- `public/logo.svg` and `public/logo-dark.svg` (StageaStuff wordmark)
- logo `aria-label`
- footer Privacy Policy / Terms links resolve to `/en/stageastuff/pages/privacy` and `/en/stageastuff/pages/terms`

Rebuild the image and recreate only the shop service after changing these:

```bash
cd /opt/stagea/infra
docker compose build shop
docker compose up -d --no-deps shop
```

### 7.2 Saleor content and menus

- Storefront Models are seeded as channel-specific pages: `storefront-homepage-stageastuff`, `storefront-chrome-stageastuff`, `storefront-products-stageastuff`, `storefront-cart-stageastuff`, `storefront-checkout-stageastuff` (PageTypes `storefront-*`, attributes from the Paper content contract).
- Content pages exist for `about`, `contact`, `shipping`, `returns`, `privacy`, `terms` under PageType `content-page`.
- Saleor menus `footer` and `navbar` point at those pages and the StageaStuff forum (`https://forum.stageastuff.com`).
- Collections `stageastuff` and `stagea-c34` are published on channel `stageastuff`.

### 7.3 Payments and channel settings

- Channel `stageastuff` uses `markAsPaidStrategy: TRANSACTION_FLOW` so Paper's Stripe transaction flow works.
- The Saleor Stripe App is installed and currently returns a **test** publishable key for `stageastuff` (Stripe test mode). Enable real keys in the Stripe app before taking live orders.
- The Stripe app stores a Connect account per Saleor channel. Channel `stageastuff` has Connect account `acct_1UsSAWL3beRlyXD4` in **restricted** status; checkout keeps failing with `Connected account is not ready` until its Stripe onboarding is finished. In Saleor Dashboard open **Apps → Stripe → Connect sellers** (`/config/connect`) and use **Onboard / Update details**, or open the account dashboard at `https://dashboard.stripe.com/acct_1UsSAWL3beRlyXD4/`.
- `NEXT_PUBLIC_ENABLE_STRIPE_PAYMENTS=true` (see `infra/.env.example`) is passed both as a build arg and runtime env so the storefront enables Stripe Elements and the server-side transaction guard.
- Dummy remains enabled in Saleor as a legacy gateway for the `test` channel; the storefront prefers Stripe when enabled.

### 7.4 Still placeholder / owner-confirmation items

- Shipping methods on `stageastuff` (Envelope, Parcel, Oversize, Freight quote) currently have **$0** channel prices. Replace with JJ-confirmed rates before taking real orders.
- Published prices remain Saleor price-estimate values and warehouse stock is demo/placeholder quantities; do not treat them as confirmed selling prices/inventory.
- Product photos: some StageaStuff items still use the shared `PHOTO COMING` placeholder.
- Orders/customer email currently uses the shared Saleor shop sender configuration on the Heff Shop host.

