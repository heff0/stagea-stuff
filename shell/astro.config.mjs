// @ts-check
import { defineConfig, envField } from "astro/config";
import node from "@astrojs/node";
import tailwindcss from "@tailwindcss/vite";

// Read the build-time origin without importing Node types (astro check runs
// without @types/node). `process` is available in Node during image builds.
const nodeEnv = /** @type {any} */ (globalThis).process?.env ?? {};

// Stagea community shell. SSR-first so that future /account, /search, and
// /api/* endpoints can run server logic. Static pages are still pre-rendered
// where they make sense (set `export const prerender = true` per page).
export default defineConfig({
  site: nodeEnv.PUBLIC_SITE_URL || "https://stageastuff.com",
  output: "server",
  adapter: node({ mode: "standalone" }),
  prefetch: {
    prefetchAll: false,
    defaultStrategy: "hover",
  },
  server: {
    host: "127.0.0.1",
    port: 4321,
  },
  vite: {
    plugins: [tailwindcss()],
  },
  // Environment contract. Declared variables are strictly typed and validated.
  // Using defaults for local dev lets the app start up with zero config, while
  // staging/production overrides can be injected via the environment (12-factor).
  env: {
    schema: {
      PUBLIC_SITE_NAME: envField.string({
        context: "client",
        access: "public",
        default: "Stagea",
      }),
      AUTH_ISSUER_URL: envField.string({
        context: "server",
        access: "secret",
        optional: true,
      }),
      AUTH_CLIENT_ID: envField.string({
        context: "server",
        access: "public",
        optional: true,
      }),
      AUTH_CLIENT_SECRET: envField.string({
        context: "server",
        access: "secret",
        optional: true,
      }),
      FORUM_URL: envField.string({
        context: "server",
        access: "secret",
        optional: true,
      }),
      WIKI_URL: envField.string({
        context: "server",
        access: "secret",
        optional: true,
      }),
      BLOG_URL: envField.string({
        context: "server",
        access: "secret",
        optional: true,
      }),
      // Internal container-network URLs for server-side API calls. Public URLs
      // above stay canonical for browser links; these avoid hairpinning back
      // through the tailnet-only edge from inside coolploy containers.
      FORUM_INTERNAL_URL: envField.string({
        context: "server",
        access: "secret",
        optional: true,
      }),
      WIKI_INTERNAL_URL: envField.string({
        context: "server",
        access: "secret",
        optional: true,
      }),
      BLOG_INTERNAL_URL: envField.string({
        context: "server",
        access: "secret",
        optional: true,
      }),
      AUTH_INTERNAL_URL: envField.string({
        context: "server",
        access: "secret",
        optional: true,
      }),
      SHOP_URL: envField.string({
        context: "server",
        access: "public",
        default: "http://localhost:3000/",
      }),
      GHOST_CONTENT_API_KEY: envField.string({
        context: "server",
        access: "secret",
        optional: true,
      }),
      PARTS_API_URL: envField.string({
        context: "server",
        access: "public",
        optional: true,
      }),
      SEARCH_API_URL: envField.string({
        context: "server",
        access: "public",
        optional: true,
      }),
    },
  },
});
