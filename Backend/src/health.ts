import { db } from "./db.js";
import { readCache, writeCache } from "./cache.js";
import { availableModels, checkAI, MODEL, tryModel } from "./estimate.js";
import { checkFoodSources } from "./foods.js";
import { json } from "./http.js";
import { checkOpenRouter, openRouterEnabled, OPENROUTER_TEXT_MODEL, OPENROUTER_VISION_MODEL } from "./openrouter.js";
import { searchWeb } from "./websearch.js";

/** GET /api/health: public. Says what works and what is set up, never any values. */
export async function health(request?: Request): Promise<Response> {
  let database = "ok";
  try {
    const pool = await db(); // also creates the tables on first run
    await pool.query("select 1");
  } catch (error) {
    console.error("health: database", error);
    database = "failed";
  }
  const set = (...names: string[]) => names.some((n) => Boolean(process.env[n]));
  const body = {
    database,
    ai: set("GEMINI_API_KEY", "GOOGLE_API_KEY") ? "set up" : "missing",
    model: MODEL,
    openrouter: openRouterEnabled() ? `${OPENROUTER_TEXT_MODEL}, photos ${OPENROUTER_VISION_MODEL}` : "off",
    sign_in: set("LEO_JWT_SECRET") && set("APPLE_BUNDLE_ID") ? "set up" : "missing",
    invite_sign_in: set("LEO_INVITE_CODE") ? "on" : "off",
    web_search: set("TAVILY_API_KEY") ? "tavily" : "off",
    usda: set("USDA_API_KEY") ? "own key" : "demo key",
    fatsecret: set("FATSECRET_CLIENT_ID") ? "set up" : "off",
  };
  // ?deep=1 also calls the AI and food databases. Kept for 10 minutes so it can't drain the free quota.
  if (request && new URL(request.url).searchParams.has("deep") && database === "ok") {
    let live = await readCache<Record<string, string>>("health:deep:v10");
    if (!live) {
      live = {
        ai_reply: await checkAI(),
        openrouter_reply: await checkOpenRouter(),
        ...(await checkFoodSources()),
        web_search_reply: process.env.TAVILY_API_KEY ? ((await searchWeb("banana", "United Kingdom")).length ? "ok" : "no results") : "off",
        checked_at: new Date().toISOString() };
      await writeCache("health:deep:v10", live, 600);
    }
    Object.assign(body, live);
  }
  const tryName = request ? new URL(request.url).searchParams.get("try") : null;
  if (tryName && /^(gemini|gemma)-[a-z0-9.-]+$/.test(tryName)) {
    // Kept 10 minutes per model, so it can't be used to drain the quota.
    const search = new URL(request!.url).searchParams.get("search") !== "0";
    const key = `health:try:${tryName}:${search}`;
    let result = await readCache<string>(key);
    if (!result) {
      result = await tryModel(tryName, search);
      await writeCache(key, result, 600);
    }
    Object.assign(body, { tried: tryName, result });
  }
  if (request && new URL(request.url).searchParams.has("models")) {
    Object.assign(body, { models: await availableModels().catch((e) => [`failed: ${(e as Error).message.slice(0, 80)}`]) });
  }
  return json(database === "ok" ? 200 : 503, body);
}
