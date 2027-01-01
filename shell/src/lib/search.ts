/**
 * Federated Search Abstraction
 *
 * Queries the NodeBB, MediaWiki, and Ghost APIs in parallel using
 * environment-injected endpoints, returning a normalized search result set.
 */

import { GHOST_CONTENT_API_KEY } from "astro:env/server";
import {
  BLOG_FETCH_URL,
  BLOG_URL,
  FORUM_FETCH_URL,
  FORUM_URL,
  WIKI_FETCH_URL,
  WIKI_URL,
} from "~/lib/config";

export type SearchSource = "forum" | "wiki" | "blog";

export interface SearchResult {
  id: string;
  title: string;
  url: string;
  snippet: string;
  source: SearchSource;
  publishedAt?: string;
  imageUrl?: string;
}

/**
 * Normalizes results from the NodeBB (Forum) Search API.
 */
async function searchForum(query: string): Promise<SearchResult[]> {
  if (!FORUM_FETCH_URL) return [];
  try {
    const url = new URL("/api/search", FORUM_FETCH_URL);
    url.searchParams.set("term", query);

    const response = await fetch(url.toString(), {
      headers: { Accept: "application/json" },
      signal: AbortSignal.timeout(3000),
    });

    if (!response.ok) return [];
    const data = await response.json();

    const posts = data.posts || [];
    return posts.slice(0, 5).map((post: any) => ({
      id: `forum-${post.pid}`,
      title: post.topic?.title || "Forum Post",
      url: new URL(`/post/${post.pid}`, FORUM_URL).toString(),
      snippet: post.content
        ? post.content.replace(/<[^>]*>/g, "").substring(0, 160) + "..."
        : "",
      source: "forum" as const,
      publishedAt: post.timestampISO,
    }));
  } catch (error) {
    console.warn("[Search] Forum search offline/failed:", error);
    return [];
  }
}

/**
 * Normalizes results from the MediaWiki API.
 */
async function searchWiki(query: string): Promise<SearchResult[]> {
  if (!WIKI_FETCH_URL) return [];
  try {
    const url = new URL("api.php", WIKI_FETCH_URL);
    url.searchParams.set("action", "query");
    url.searchParams.set("list", "search");
    url.searchParams.set("srsearch", query);
    url.searchParams.set("format", "json");
    url.searchParams.set("utf8", "1");

    const response = await fetch(url.toString(), {
      signal: AbortSignal.timeout(3000),
    });

    if (!response.ok) return [];
    const data = await response.json();

    const searchResults = data.query?.search || [];
    return searchResults.slice(0, 5).map((item: any) => ({
      id: `wiki-${item.pageid}`,
      title: item.title,
      url: new URL(
        `index.php?title=${encodeURIComponent(item.title)}`,
        WIKI_URL,
      ).toString(),
      snippet: item.snippet
        ? item.snippet.replace(/<[^>]*>/g, "").replace(/&quot;/g, '"') + "..."
        : "",
      source: "wiki" as const,
      publishedAt: item.timestamp,
    }));
  } catch (error) {
    console.warn("[Search] Wiki search offline/failed:", error);
    return [];
  }
}

/**
 * Normalizes results from the Ghost (Blog) Content API.
 */
async function searchBlog(query: string): Promise<SearchResult[]> {
  if (!BLOG_FETCH_URL) return [];
  if (!GHOST_CONTENT_API_KEY || GHOST_CONTENT_API_KEY === "change-me") return [];
  try {
    const url = new URL("/ghost/api/content/posts/", BLOG_FETCH_URL);
    url.searchParams.set("key", GHOST_CONTENT_API_KEY);
    url.searchParams.set("limit", "5");
    url.searchParams.set("filter", `title:~'${query.replace(/'/g, "\\'")}'`);

    const response = await fetch(url.toString(), {
      signal: AbortSignal.timeout(3000),
    });

    if (!response.ok) return [];
    const data = await response.json();

    const posts = data.posts || [];
    return posts.map((post: any) => ({
      id: `blog-${post.id}`,
      title: post.title,
      url: post.url || new URL(post.slug, BLOG_URL).toString(),
      snippet: post.custom_excerpt || post.excerpt || "",
      source: "blog" as const,
      publishedAt: post.published_at,
      imageUrl: post.feature_image,
    }));
  } catch (error) {
    console.warn("[Search] Blog search offline/failed:", error);
    return [];
  }
}

/**
 * Executes federated search across the community services in parallel and
 * returns aggregated results.
 */
export async function runFederatedSearch(
  query: string,
): Promise<SearchResult[]> {
  const sanitizedQuery = query.trim();
  if (!sanitizedQuery) return [];

  const [forumResults, wikiResults, blogResults] = await Promise.all([
    searchForum(sanitizedQuery),
    searchWiki(sanitizedQuery),
    searchBlog(sanitizedQuery),
  ]);

  return [...blogResults, ...forumResults, ...wikiResults];
}
