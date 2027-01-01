// Runtime service URLs for SSR pages.
//
// Astro inlines `access: "public"` env values at build time, which baked the
// localhost defaults into the production shell image. Reading these through
// `access: "secret"` (server-only) variables keeps the same image portable
// across local, staging, and production deployments.
import {
  AUTH_INTERNAL_URL as authInternalUrl,
  AUTH_ISSUER_URL as authIssuerUrl,
  BLOG_INTERNAL_URL as blogInternalUrl,
  BLOG_URL as blogUrl,
  FORUM_INTERNAL_URL as forumInternalUrl,
  FORUM_URL as forumUrl,
  WIKI_INTERNAL_URL as wikiInternalUrl,
  WIKI_URL as wikiUrl,
} from "astro:env/server";

// Canonical public URLs for navigation and result links.
export const FORUM_URL = forumUrl || "http://localhost:4567/";
export const WIKI_URL = wikiUrl || "http://localhost:8080/w/";
export const BLOG_URL = blogUrl || "http://localhost:2368/";
export const AUTH_ISSUER_URL = authIssuerUrl || "";

// Server-side fetch URLs. In Compose these point at internal service names
// (`http://forum:4567/`, `http://wiki/`, `http://blog:2368/`, `http://auth:8080`)
// so SSR calls work even when the public site is tailnet-only and the Docker
// host is not itself a tailnet node.
export const FORUM_FETCH_URL = forumInternalUrl || FORUM_URL;
export const WIKI_FETCH_URL = wikiInternalUrl || WIKI_URL;
export const BLOG_FETCH_URL = blogInternalUrl || BLOG_URL;
export const AUTH_FETCH_URL = authInternalUrl || AUTH_ISSUER_URL;
