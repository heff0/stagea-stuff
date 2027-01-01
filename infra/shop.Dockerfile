# Saleor Storefront production image, based on shop/Dockerfile (upstream
# saleor/storefront). Kept in this repo only to apply a one-line workaround:
#
# Next.js 16.4.x `partialPrefetching: true` can leave a partially-prerendered
# HTML response open forever after the last Suspense boundary resolves (whole
# page present, no </body></html>, no connection close). That breaks curl,
# fetch().text(), crawlers, and load balancers. Upstream fix landed after 16.4;
# see vercel/next.js#100621. Disabling partialPrefetching fixes the stream.
#
# Context: shop/ (submodule). Build from the repo root:
#   docker build -f infra/shop.Dockerfile -t ghcr.io/heff0/stagea-shop:local shop \
#     --build-arg NEXT_PUBLIC_SALEOR_API_URL=... \
#     --build-arg NEXT_PUBLIC_STOREFRONT_URL=... \
#     --build-arg NEXT_PUBLIC_DEFAULT_CHANNEL=...
FROM node:24-alpine AS base

# Install dependencies only when needed
FROM base AS builder
# Check https://github.com/nodejs/docker-node/tree/b4117f9333da4138b03a546ec926ef50a31506c3#nodealpine to understand why libc6-compat might be needed.
RUN apk add --no-cache libc6-compat
WORKDIR /app

ENV PNPM_HOME="/pnpm"
ENV PATH="$PNPM_HOME:$PATH"
RUN corepack enable

COPY ./.npmrc package.json pnpm-lock.yaml ./
RUN pnpm i --frozen-lockfile --prefer-offline

# Ordered from least likely to most likely to be updated
COPY \
    ./global.d.ts \
    ./knip.config.ts \
    ./next.config.js \
    ./paper-version.json \
    ./postcss.config.cjs \
    ./tailwind.config.cjs \
    ./tsconfig.json \
    ./.graphqlrc.ts \
    ./
COPY ./messages ./messages/
COPY ./public ./public/
COPY ./eslint ./eslint/
COPY ./src ./src/

# StageaStuff branding and policy links stay outside the upstream shop/
# submodule. These edits are build-time only and apply to the StageaStuff image.
RUN sed -i \
    -e 's/siteName: "Saleor Store"/siteName: "StageaStuff"/' \
    -e 's/copyrightHolder: "Saleor Store"/copyrightHolder: "StageaStuff"/' \
    -e 's/organizationName: "Saleor Store"/organizationName: "StageaStuff"/' \
    -e 's/defaultBrand: "Saleor Store"/defaultBrand: "StageaStuff"/' \
    -e 's/tagline: "Discover our collection."/tagline: "Nissan Stagea C34 parts and community gear."/' \
    -e 's/description: "Shop our collection."/description: "StageaStuff shop — parts, tools, and gear for the Nissan Stagea C34 (WC34)."/' \
    -e 's/logoAriaLabel: "Store"/logoAriaLabel: "StageaStuff"/' \
    -e 's/titleTemplate: "%s | Saleor Store"/titleTemplate: "%s | StageaStuff"/' \
    src/config/brand.ts \
 && sed -i 's/ariaLabel = "Paper by Saleor"/ariaLabel = "StageaStuff"/' src/ui/components/shared/logo.tsx \
 && sed -i \
    -e 's#href="/privacy"#href="/en/stageastuff/pages/privacy"#' \
    -e 's#href="/terms"#href="/en/stageastuff/pages/terms"#' \
    src/ui/components/footer.tsx \
 && sed -i '/title: { default: brandConfig.siteName, template: brandConfig.titleTemplate },/d' 'src/app/(storefront)/[locale]/[channel]/(main)/layout.tsx' \
 && sed -i \
    -e 's#"shippingBody": "Free shipping on orders over {freeShippingThreshold}. Standard delivery 3-5 business days."#"shippingBody": "Shipping options and prices are shown at checkout before you place your order."#' \
    -e 's#"returnsBody": "Free returns within {returnsWindowDays} days of purchase. Items must be unworn with tags attached."#"returnsBody": "Returns within {returnsWindowDays} days of purchase may be accepted. Contact admin@stageastuff.com before returning an item."#' \
    messages/en.json \
 && printf '%s\n' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 46" role="img" aria-label="StageaStuff"><text x="4" y="32" font-family="Arial, Helvetica, sans-serif" font-size="25" font-weight="800" letter-spacing="-1" fill="#0a0c0f">STAGEA<tspan fill="#ff7a45">STUFF</tspan></text></svg>' > public/logo.svg \
 && printf '%s\n' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 46" role="img" aria-label="StageaStuff"><text x="4" y="32" font-family="Arial, Helvetica, sans-serif" font-size="25" font-weight="800" letter-spacing="-1" fill="#ffffff">STAGEA<tspan fill="#ff7a45">STUFF</tspan></text></svg>' > public/logo-dark.svg

# Workaround for vercel/next.js#100621 (see header comment).
RUN sed -i 's/partialPrefetching: true/partialPrefetching: false/' next.config.js

# Disable telemetry (build + runtime)
ENV NEXT_TELEMETRY_DISABLED=1

ARG NEXT_PUBLIC_SALEOR_API_URL
ENV NEXT_PUBLIC_SALEOR_API_URL=${NEXT_PUBLIC_SALEOR_API_URL}

ARG NEXT_PUBLIC_STOREFRONT_URL
ENV NEXT_PUBLIC_STOREFRONT_URL=${NEXT_PUBLIC_STOREFRONT_URL}

ARG NEXT_PUBLIC_CHECKOUT_URL
ENV NEXT_PUBLIC_CHECKOUT_URL=${NEXT_PUBLIC_CHECKOUT_URL}

ARG NEXT_PUBLIC_DEFAULT_CHANNEL
ENV NEXT_PUBLIC_DEFAULT_CHANNEL=${NEXT_PUBLIC_DEFAULT_CHANNEL:-default-channel}

ARG NEXT_PUBLIC_ENABLE_STRIPE_PAYMENTS
ENV NEXT_PUBLIC_ENABLE_STRIPE_PAYMENTS=${NEXT_PUBLIC_ENABLE_STRIPE_PAYMENTS:-false}

# Build Next.js
RUN NEXT_OUTPUT=standalone \
    pnpm build

# Production image, copy all the files and run next
FROM base AS runner
WORKDIR /app

ENV NODE_ENV=production

RUN addgroup --system --gid 1001 nodejs
RUN adduser --system --uid 1001 nextjs

# Set the correct permission for prerender cache
RUN mkdir .next
RUN chown nextjs:nodejs .next

COPY --from=builder --chown=nextjs:nodejs /app/public ./public
COPY --from=builder --chown=nextjs:nodejs /app/.next/standalone ./
COPY --from=builder --chown=nextjs:nodejs /app/.next/static ./.next/static

USER nextjs

ARG NEXT_PUBLIC_SALEOR_API_URL
ENV NEXT_PUBLIC_SALEOR_API_URL=${NEXT_PUBLIC_SALEOR_API_URL}

ARG NEXT_PUBLIC_STOREFRONT_URL
ENV NEXT_PUBLIC_STOREFRONT_URL=${NEXT_PUBLIC_STOREFRONT_URL}

ARG NEXT_PUBLIC_CHECKOUT_URL
ENV NEXT_PUBLIC_CHECKOUT_URL=${NEXT_PUBLIC_CHECKOUT_URL}

# Note: takes the value from NEXT_PUBLIC_ENABLE_STRIPE_PAYMENTS as it's only
# reflecting to the backend server whether the Stripe integration is enabled
ARG NEXT_PUBLIC_ENABLE_STRIPE_PAYMENTS
ENV ENABLE_STRIPE_PAYMENTS=${NEXT_PUBLIC_ENABLE_STRIPE_PAYMENTS:-false}

CMD ["node", "server.js"]
