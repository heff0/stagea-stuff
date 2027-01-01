// Runtime service URLs for SSR pages.
//
// Astro inlines `access: "public"` env values at build time, which baked the
// localhost defaults into the production shell image. Reading these through
// `access: "secret"` (server-only) variables keeps the same image portable
// across local, staging, and production deployments.
import {
  FORUM_URL as forumUrl,
  WIKI_URL as wikiUrl,
  BLOG_URL as blogUrl,
} from "astro:env/server";

export const FORUM_URL = forumUrl || "http://localhost:4567/";
export const WIKI_URL = wikiUrl || "http://localhost:8080/w/";
export const BLOG_URL = blogUrl || "http://localhost:2368/";
