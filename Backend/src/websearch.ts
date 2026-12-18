import { readCache, writeCache } from "./cache.js";
import { normalize } from "./foods.js";

export type WebResult = { title: string; url: string; snippet: string };

/**
 * Web search for estimates, through Tavily (tavily.com: 1,000 free searches a month, no card).
 * Google's own search inside Gemini isn't free on current models. Off without TAVILY_API_KEY.
 * Results are cached for 30 days, so the same food is only searched once.
 */
export async function searchWeb(food: string, country: string | undefined): Promise<WebResult[]> {
  const key = process.env.TAVILY_API_KEY;
  if (!key) return [];
  const query = `${food} calories nutrition per 100g${country ? ` ${country}` : ""}`;
  const cacheKey = `web:${normalize(query)}`;
  const saved = await readCache<WebResult[]>(cacheKey);
  if (saved) return saved;
  try {
    const res = await fetch("https://api.tavily.com/search", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: `Bearer ${key}` },
      body: JSON.stringify({ query, max_results: 8, search_depth: "basic", include_answer: false }),
      signal: AbortSignal.timeout(6000),
    });
    if (!res.ok) {
      console.error(`web search ${res.status}`);
      return [];
    }
    const data = (await res.json()) as { results?: { title?: string; url?: string; content?: string }[] };
    const results = (data.results ?? [])
      .filter((r) => r.url && /^https?:\/\//.test(r.url))
      .map((r) => ({ title: r.title ?? "", url: r.url!, snippet: (r.content ?? "").replace(/\s+/g, " ").slice(0, 500) }));
    if (results.length) await writeCache(cacheKey, results, 30 * 24 * 60 * 60);
    return results;
  } catch (error) {
    console.error("web search failed", (error as Error).message);
    return [];
  }
}
