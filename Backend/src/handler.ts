import { AdjustRequest, AnalyzeRequest, EstimateRequest, GroupFoodsRequest, TidyRequest, type EstimateResult } from "./schema.js";
import { adjustFood, analyzePeriod, estimate, groupFoods, EstimateError, MODEL, PROMPT_VERSION, tidyTexts } from "./estimate.js";
import { requireCaller } from "./auth.js";
import { countEstimate } from "./sync.js";
import { HttpError, json } from "./http.js";
import { readCache, writeCache } from "./cache.js";
import { normalize } from "./foods.js";
import { createHash } from "node:crypto";


/**
 * Text-only estimates are shared: the same line ("flat white", "2 eggs on toast") is answered
 * from the cache for everyone for 30 days, without calling the AI or counting against the limit.
 * Photos and edits of an earlier entry are always estimated fresh.
 */
function cacheKey(req: EstimateRequest): string | undefined {
  if (req.image || req.previous || !req.text?.trim()) return undefined;
  const parts = [MODEL, PROMPT_VERSION, req.bias, normalize(req.location ?? ""), normalize(req.text)];
  return `estimate:${createHash("sha256").update(parts.join("|")).digest("hex")}`;
}

const ESTIMATE_TTL = 30 * 24 * 60 * 60;
const TIDY_TTL = 90 * 24 * 60 * 60;

/**
 * POST /api/tidy: rewrites lines for display only. Nothing is estimated and no entry changes;
 * the app stores the text next to what was typed. Each line is cached, so a line is tidied once.
 */
export async function handleTidy(request: Request): Promise<Response> {
  if (request.method !== "POST") return json(405, { error: "Use POST." });
  try {
    await requireCaller(request);
    let body: unknown;
    try {
      body = await request.json();
    } catch {
      return json(400, { error: "Body must be JSON." });
    }
    const parsed = TidyRequest.safeParse(body);
    if (!parsed.success) return json(400, { error: parsed.error.issues[0]?.message ?? "Invalid request." });
    const texts = parsed.data.texts;
    const foods = texts.map((_, i) => parsed.data.foods?.[i] ?? []);
    const keys = texts.map((t, i) => {
      const photo = foods[i]!.map(normalize).join(",");
      return `tidy:${createHash("sha256").update(`${MODEL}|4|${normalize(t)}|${photo}`).digest("hex")}`;
    });
    const saved = await Promise.all(keys.map((k) => readCache<string>(k)));
    const missing = texts.map((t, i) => (saved[i] === undefined && (t.trim() || foods[i]!.length) ? i : -1)).filter((i) => i >= 0);
    if (missing.length > 0) {
      const fresh = await tidyTexts(missing.map((i) => texts[i]!), missing.map((i) => foods[i]!));
      await Promise.all(missing.map(async (index, n) => {
        saved[index] = fresh[n]!;
        if (fresh[n] !== texts[index]) await writeCache(keys[index]!, fresh[n], TIDY_TTL);
      }));
    }
    return json(200, { tidy: texts.map((t, i) => saved[i] ?? t) });
  } catch (error) {
    if (error instanceof HttpError || error instanceof EstimateError) return json(error.status, { error: error.message });
    console.error(error);
    return json(500, { error: "Something went wrong." });
  }
}

/** POST /api/adjust: applies a change described in words ("no syrup") to one food. */
export async function handleAdjust(request: Request): Promise<Response> {
  if (request.method !== "POST") return json(405, { error: "Use POST." });
  try {
    const userID = await requireCaller(request);
    let body: unknown;
    try {
      body = await request.json();
    } catch {
      return json(400, { error: "Body must be JSON." });
    }
    const parsed = AdjustRequest.safeParse(body);
    if (!parsed.success) return json(400, { error: parsed.error.issues[0]?.message ?? "Invalid request." });
    if (!parsed.data.location) parsed.data.location = countryName(request.headers.get("x-vercel-ip-country"));
    if (userID) await countEstimate(userID);
    return json(200, await adjustFood(parsed.data));
  } catch (error) {
    if (error instanceof HttpError || error instanceof EstimateError) return json(error.status, { error: error.message });
    console.error(error);
    return json(500, { error: "Something went wrong." });
  }
}

/** POST /api/analyze: recommendations for one period of the journal. Counts as one estimate. */
export async function handleAnalyze(request: Request): Promise<Response> {
  if (request.method !== "POST") return json(405, { error: "Use POST." });
  try {
    const userID = await requireCaller(request);
    let body: unknown;
    try {
      body = await request.json();
    } catch {
      return json(400, { error: "Body must be JSON." });
    }
    const parsed = AnalyzeRequest.safeParse(body);
    if (!parsed.success) return json(400, { error: parsed.error.issues[0]?.message ?? "Invalid request." });
    if (userID) await countEstimate(userID);
    return json(200, await analyzePeriod(parsed.data));
  } catch (error) {
    if (error instanceof HttpError || error instanceof EstimateError) return json(error.status, { error: error.message });
    console.error(error);
    return json(500, { error: "Something went wrong." });
  }
}

/**
 * POST /api/group-foods: groups food names for Analysis → Most eaten. Not counted as an estimate:
 * the app asks once per new name and keeps the answer.
 */
export async function handleGroupFoods(request: Request): Promise<Response> {
  if (request.method !== "POST") return json(405, { error: "Use POST." });
  try {
    await requireCaller(request);
    let body: unknown;
    try {
      body = await request.json();
    } catch {
      return json(400, { error: "Body must be JSON." });
    }
    const parsed = GroupFoodsRequest.safeParse(body);
    if (!parsed.success) return json(400, { error: parsed.error.issues[0]?.message ?? "Invalid request." });
    return json(200, await groupFoods(parsed.data));
  } catch (error) {
    if (error instanceof HttpError || error instanceof EstimateError) return json(error.status, { error: error.message });
    console.error(error);
    return json(500, { error: "Something went wrong." });
  }
}

/** Shared request handling for the Vercel function and the local dev server. */
export async function handleEstimate(request: Request): Promise<Response> {
  if (request.method !== "POST") return json(405, { error: "Use POST." });

  let userID: string | undefined;
  try {
    userID = await requireCaller(request);
  } catch (error) {
    if (error instanceof HttpError) return json(error.status, { error: error.message });
    console.error(error);
    return json(500, { error: "Something went wrong." });
  }

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return json(400, { error: "Body must be JSON." });
  }
  const parsed = EstimateRequest.safeParse(body);
  if (!parsed.success) return json(400, { error: parsed.error.issues[0]?.message ?? "Invalid request." });
  // Without the user's town, the country Vercel sees the request from still points the search at
  // local supermarkets and databases (Tesco and M&S in the UK, for example).
  if (!parsed.data.location) parsed.data.location = countryName(request.headers.get("x-vercel-ip-country"));

  // Stream newline-delimited JSON: {"stage":...} lines while working, then {"result":...} or {"error":...}.
  const encoder = new TextEncoder();
  const stream = new ReadableStream<Uint8Array>({
    async start(controller) {
      const send = (line: unknown) => controller.enqueue(encoder.encode(JSON.stringify(line) + "\n"));
      try {
        const key = cacheKey(parsed.data);
        const saved = key ? await readCache<EstimateResult>(key) : undefined;
        if (saved) {
          send({ result: saved });
        } else {
          if (userID) await countEstimate(userID);
          const result = await estimate(parsed.data, (stage) => send({ stage }));
          if (key && result.items.length > 0) await writeCache(key, result, ESTIMATE_TTL);
          send({ result });
        }
      } catch (error) {
        if (error instanceof HttpError) send({ error: error.message, status: error.status });
        else if (error instanceof EstimateError) send({ error: error.message, status: error.status });
        else {
          console.error(error);
          send({ error: "Something went wrong.", status: 500 });
        }
      }
      controller.close();
    },
  });
  return new Response(stream, {
    status: 200,
    headers: { "content-type": "application/x-ndjson", "cache-control": "no-store" },
  });
}

function countryName(code: string | null): string | undefined {
  if (!code || !/^[A-Z]{2}$/.test(code)) return undefined;
  try {
    return new Intl.DisplayNames(["en"], { type: "region" }).of(code);
  } catch {
    return undefined;
  }
}
