import { ApiError, GoogleGenAI, ThinkingLevel, type GenerateContentResponse, type Part } from "@google/genai";
import { searchFoods, type Food } from "./foods.js";
import { searchWeb, type WebResult } from "./websearch.js";
import { callOpenRouter, openRouterEnabled, OpenRouterError } from "./openrouter.js";
import { AdjustResult, AnalyzeResult, EstimateResult, GroupFoodsResult, SubmittedEstimate, submitEstimateSchema, TIDY_RULES, type AdjustRequest, type AnalyzeRequest, type EstimateRequest, type GroupFoodsRequest } from "./schema.js";

/**
 * Gemini 3.6 Flash: free tier and answers in seconds. (Tested Dec 2026: Gemini 2.5 is closed to new
 * users, Gemma 4 31B took 30-70 s, and Google Search inside Gemini is not free on any current model.)
 */
export const MODEL = process.env.LEO_ESTIMATE_MODEL ?? "gemini-3.6-flash";
/** Used when the main model is overloaded or out of free quota. Answers in about a second. */
const FALLBACK_MODEL = process.env.LEO_FALLBACK_MODEL ?? "gemma-4-26b-a4b-it";
const MAIN_TIMEOUT_MS = Number(process.env.LEO_MODEL_TIMEOUT_MS ?? 20_000);
/** Google Search inside Gemini: only for a paid key. Set LEO_GOOGLE_SEARCH=1 to use it. */
const GOOGLE_SEARCH = process.env.LEO_GOOGLE_SEARCH === "1";

/** Thinking settings differ by family: Gemini 2.5 takes a token budget, Gemini 3 and Gemma a level. */
function thinkingFor(model: string, effort: "low" | "normal") {
  if (model.startsWith("gemini-2.5")) return { thinkingBudget: effort === "low" ? 0 : 1024 };
  // Gemma at HIGH took over a minute per meal; MINIMAL answers in seconds.
  if (model.startsWith("gemma")) return { thinkingLevel: ThinkingLevel.MINIMAL };
  if (model.includes("flash-lite")) return { thinkingLevel: effort === "low" ? ThinkingLevel.MINIMAL : ThinkingLevel.LOW };
  return { thinkingLevel: ThinkingLevel.LOW };
}

/** Bump when the prompt changes, so cached estimates made with the old prompt are not reused. */
export const PROMPT_VERSION = "8";

const SYSTEM_PROMPT = `You are Leo, the nutrition estimator of a personal food journal app.

The user describes what they ate in free text, sends a photo, or both. Break the meal into its
separate foods and drinks and estimate calories, protein, carbohydrate and fat for each, for the
portion actually eaten. When the text gives an amount or weight, use exactly that. When it doesn't, pick the portion
the words imply ("large", "a bowl of", "a slice") and state its weight in grams. When a photo and
text disagree, trust the text.

Check every food against published values before answering. The request may include numbered
web search results (W1, W2...) and food database references (R1, R2...):
- For branded, packaged, supermarket, chain-restaurant or café items, prefer the brand's own
  published nutrition.
- For plain foods (fruit, eggs, rice, bread), find the typical weight of the size described and
  the per-100 g values, preferring sources from the user's country when one is given.
- Compare every result that is clearly the same food. When they disagree, say which you trusted
  and why. Ignore results about a different food.
- If you have Google Search, use it the same way. With no results to go on, use your own
  knowledge and say so.

Answer with one JSON object only, no other text, matching this JSON Schema:
${JSON.stringify(submitEstimateSchema)}

Writing:
- description: 1-2 sentences about what was eaten and the portion you assumed, with its weight.
- reasoning: 3-5 sentences written to the user. Name the sources you used (for example the
  supermarket or database), the weight you assumed and why, the typical range when sizes vary,
  and anything notable about the food (where its calories mostly come from, fibre, sugar).
- source_urls: required whenever results were given. List the label of every web result and
  database reference whose numbers you read, used or compared, usually 2-6 of them, exactly as
  labels: ["W1", "W3", "R2"]. Never write web addresses yourself.
Keep item names short and in the user's language. Numbers are plain numbers (no units). If the
input is not food or drink, answer with an empty items list and confidence 0 and explain why.`;

const BIAS_NOTE: Record<EstimateRequest["bias"], string> = {
  muchLower:
    "The user wants deliberate underestimates. When sources or portions vary, go about 15% below the lowest credible value.",
  lower: "When sources or portions vary, use the lower end of the credible range (about the 30th percentile).",
  balanced: "When sources or portions vary, use the most likely value with no adjustment.",
  higher:
    "When sources or portions vary, use the upper end of the credible range (about the 85th percentile), and count cooking oils and sauces generously.",
  muchHigher:
    "The user wants a safety margin. When sources or portions vary, go about 20% above the highest credible value, and count cooking oils and sauces generously.",
};

/** Progress the app shows while it waits. */
export type Stage = "searching" | "reading" | "calculating";

export class EstimateError extends Error {
  constructor(message: string, readonly status: number) {
    super(message);
  }
}

let client: GoogleGenAI | undefined;

/**
 * Rewrites lines for display only (see TIDY_RULES): no nutrition, no search, one quick call for
 * the whole batch. Lines the model leaves out come back unchanged.
 */
/** Lowercase letters and digits only, for spotting repeats. */
function simplify(text: string): string {
  return text.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();
}

export async function tidyTexts(texts: string[], foods: string[][] = []): Promise<string[]> {
  // Photo foods that only repeat the note (or each other) would make the line say things twice.
  const seen = (i: number) => {
    const note = simplify(texts[i] ?? "");
    const kept: string[] = [];
    for (const food of (foods[i] ?? []).map((f) => f.trim()).filter(Boolean)) {
      const f = simplify(food);
      if (!f || (note && (note.includes(f) || f.includes(note)))) continue;
      if (kept.some((k) => simplify(k) === f)) continue;
      kept.push(food);
    }
    return kept;
  };
  if (process.env.LEO_MOCK === "1") {
    return texts.map((t, i) => mockTidy([...seen(i), t.trim()].filter(Boolean).join(", ")));
  }
  const numbered = texts
    .map((t, i) => {
      const typed = t.replace(/\s+/g, " ").trim();
      const photo = seen(i);
      if (photo.length === 0) return `${i + 1}. ${typed}`;
      return `${i + 1}. Typed note: ${typed ? `"${typed}"` : "(none)"} | Foods recognised in the photo: ${photo.join(", ")}`;
    })
    .join("\n");
  let response: GenerateContentResponse;
  try {
    response = await callModel(
      {
        contents: [{ role: "user", parts: [{ text: numbered }] }],
        config: {
          systemInstruction: `You tidy food journal lines for display. For each numbered line, write: ${TIDY_RULES}
Some lines come from a meal photo: they give the typed note (maybe none) and the foods recognised in the photo. For these, ignore the list style above: Name the meal as a whole in a few plain words, the way a person would say it (for example "Breakfast plate with juice", "Chicken salad", "Pasta bolognese"), not a list of every item on the plate. Six words at most. Add a detail from the note only if it matters, such as "half portion" or "no cheese". Where the note and the photo disagree, the note wins.
Answer with only a JSON array of strings, one per line, in the same order.`,
          temperature: 0,
          maxOutputTokens: 4096,
          responseMimeType: "application/json",
        },
      },
      "low",
    );
  } catch (error) {
    if (error instanceof ApiError && error.status === 429) throw new EstimateError("Busy right now, try again in a moment.", 429);
    if (error instanceof EstimateError) throw error;
    throw new EstimateError("Couldn't tidy right now.", 502);
  }
  let answer: unknown;
  try {
    const text = response.text ?? "";
    answer = JSON.parse(text.slice(text.indexOf("["), text.lastIndexOf("]") + 1));
  } catch {
    answer = [];
  }
  const lines = Array.isArray(answer) ? answer : [];
  return texts.map((original, i) => {
    const line = lines[i];
    return typeof line === "string" && line.trim() ? line.trim().slice(0, 1000) : original;
  });
}

const ADJUST_PROMPT = `You update one food in a food journal after the user describes a change to it.
You get the food as JSON (name, quantity, calories, protein_g, carbs_g, fat_g) and the change in the user's words.
Apply only that change and keep everything else as it was:
- Removing part of the food ("no syrup", "without the bun", "drained"): take that part's share out of every number.
- Swapping something ("with oat milk", "grilled not fried", "diet coke"): replace that part's values with the new one's.
- Changing the amount ("half", "two of them", "250 g"): scale every number and update the quantity.
- Adding something ("with butter", "extra cheese"): add its typical values.
Use published nutrition values; for packaged foods, the drained or "without" figures the brand gives.
Update the name so it describes the food after the change, short and in the user's language (for example "Peaches in syrup" becomes "Peaches, drained").
Keep the quantity unless the change is about the amount or weight.
If the change makes no sense for this food, return it unchanged and say why in the note.
Answer with one JSON object only, no other text:
{"food": {"name": string, "quantity": string, "calories": number, "protein_g": number, "carbs_g": number, "fat_g": number}, "note": "one short sentence saying what you changed and by how much"}
Numbers are plain numbers, rounded to whole calories and one decimal for grams.`;

/** Applies a change described in words to one food. No web search: one quick call. */
export async function adjustFood(req: AdjustRequest): Promise<AdjustResult> {
  if (process.env.LEO_MOCK === "1") return mockAdjust(req);
  let response: GenerateContentResponse;
  try {
    response = await callModel(
      {
        contents: [{
          role: "user",
          parts: [{ text: [
            `Food: ${JSON.stringify(req.food)}`,
            `Change: ${req.change}`,
            req.location ? `I'm in ${req.location}; prefer nutrition published there.` : "",
          ].filter(Boolean).join("\n") }],
        }],
        config: { systemInstruction: ADJUST_PROMPT, temperature: 0, maxOutputTokens: 2048, responseMimeType: "application/json" },
      },
      "low",
    );
  } catch (error) {
    if (error instanceof ApiError && error.status === 429) throw new EstimateError("Busy right now, try again in a moment.", 429);
    if (error instanceof EstimateError) throw error;
    throw new EstimateError("Couldn't apply that change right now.", 502);
  }
  const text = response.text ?? "";
  let parsed;
  try {
    parsed = AdjustResult.safeParse(JSON.parse(text.slice(text.indexOf("{"), text.lastIndexOf("}") + 1)));
  } catch {
    parsed = undefined;
  }
  if (!parsed?.success) throw new EstimateError("The change came back in an unexpected shape. Try again.", 502);
  const f = parsed.data.food;
  const round1 = (n: number) => Math.round(n * 10) / 10;
  console.log(`adjust: ${response.modelVersion ?? "?"}, ${req.food.calories} -> ${Math.round(f.calories)} kcal`);
  return {
    food: { name: f.name.trim() || req.food.name, quantity: f.quantity.trim() || req.food.quantity, calories: Math.round(f.calories), protein_g: round1(f.protein_g), carbs_g: round1(f.carbs_g), fat_g: round1(f.fat_g) },
    note: parsed.data.note.trim(),
  };
}

const ANALYZE_PROMPT = `You are Leo, a friendly nutrition coach inside a food journal app.
You get one period of the user's journal as JSON: their goals, daily totals, the foods they ate, weigh-ins and profile.
Look at what actually happened and give practical, specific feedback:
- Compare average calories, protein, carbs and fat with the goals; say how many days were on target.
- Name real foods or meals from the data when you suggest a change ("swap the evening crisps", "add eggs to breakfast").
- Mention weight change only if there are weigh-ins, and relate it to the calories eaten and the weight goal.
- If only a few days or meals are logged, say the picture is incomplete and keep the advice light.
- Be encouraging and plain-spoken. No medical claims or diagnoses, no extreme diets, never below 1,200 kcal a day.
Answer with one JSON object only, no other text:
{"headline": "one sentence summing up the period", "tips": [{"kind": "good" | "improve" | "tip", "title": "3-6 words", "detail": "one or two short sentences"}]}
Give 3 to 5 tips: at least one "good" if anything went well, then the most useful "improve" items. Use the user's units (kcal, g, kg).`;

/** Short coaching feedback for one period of the journal. One quick call, NVIDIA first. */
export async function analyzePeriod(req: AnalyzeRequest): Promise<AnalyzeResult> {
  if (process.env.LEO_MOCK === "1") {
    return {
      headline: `Mock: a steady ${req.period.toLowerCase()} with room to add protein.`,
      tips: [
        { kind: "good", title: "Calories close to goal", detail: "Most days landed within 10% of your target." },
        { kind: "improve", title: "Add protein at breakfast", detail: "Breakfasts were light on protein; try Greek yogurt or eggs." },
        { kind: "tip", title: "Log the snacks too", detail: "A few days look short; small snacks add up." },
      ],
    };
  }
  let response: GenerateContentResponse;
  try {
    response = await callModel(
      {
        contents: [{ role: "user", parts: [{ text: `Period: ${req.period}\nJournal: ${req.digest}` }] }],
        config: { systemInstruction: ANALYZE_PROMPT, temperature: 0.3, maxOutputTokens: 2048, responseMimeType: "application/json" },
      },
      "low",
    );
  } catch (error) {
    if (error instanceof ApiError && error.status === 429) throw new EstimateError("Busy right now, try again in a moment.", 429);
    if (error instanceof EstimateError) throw error;
    throw new EstimateError("Couldn't get recommendations right now.", 502);
  }
  const text = response.text ?? "";
  let parsed;
  try {
    parsed = AnalyzeResult.safeParse(JSON.parse(text.slice(text.indexOf("{"), text.lastIndexOf("}") + 1)));
  } catch {
    parsed = undefined;
  }
  if (!parsed?.success) throw new EstimateError("The recommendations came back in an unexpected shape. Try again.", 502);
  console.log(`analyze: ${response.modelVersion ?? "?"}, ${parsed.data.tips.length} tips`);
  return {
    headline: parsed.data.headline.trim(),
    tips: parsed.data.tips.filter((t) => t.title.trim()).map((t) => ({ kind: t.kind, title: t.title.trim(), detail: t.detail.trim() })),
  };
}

const GROUP_PROMPT = `You group food names from a food journal so the same food counts once.
You get "names" to group and "known" group names already in use.
Give every name one short group name (1-4 words, capitalised like a title, in the user's language):
- Same food, different wording or small changes: one group ("Oat latte", "latte with oat milk", "Flat white oat" -> "Oat latte").
- Use a known group name when the food fits it; only invent a new one when none fits.
- Keep foods that are really different apart ("Latte" and "Oat latte" are different; "Apple" and "Apple pie" are different).
- Drop amounts, brands and cooking words that don't change the food ("2 eggs", "Tesco eggs", "eggs" -> "Eggs").
Answer with one JSON object only: {"groups": {"<name exactly as given>": "<group name>", ...}} with every name as a key.`;

/** Maps journal food names to shared groups. One quick call, NVIDIA first. */
export async function groupFoods(req: GroupFoodsRequest): Promise<GroupFoodsResult> {
  if (process.env.LEO_MOCK === "1") {
    const groups: Record<string, string> = {};
    for (const name of req.names) {
      const base = name.toLowerCase().replace(/\(.*?\)|\d+\s*(g|ml|x)?\b/g, "").replace(/\b(with|a|an|the|of|small|large|regular)\b/g, " ").replace(/\s+/g, " ").trim();
      groups[name] = base ? base[0].toUpperCase() + base.slice(1) : name;
    }
    return { groups };
  }
  let response: GenerateContentResponse;
  try {
    response = await callModel(
      {
        contents: [{ role: "user", parts: [{ text: JSON.stringify({ names: req.names, known: req.known }) }] }],
        config: { systemInstruction: GROUP_PROMPT, temperature: 0, maxOutputTokens: 4096, responseMimeType: "application/json" },
      },
      "low",
    );
  } catch (error) {
    if (error instanceof ApiError && error.status === 429) throw new EstimateError("Busy right now, try again in a moment.", 429);
    if (error instanceof EstimateError) throw error;
    throw new EstimateError("Couldn't group foods right now.", 502);
  }
  const text = response.text ?? "";
  let parsed;
  try {
    parsed = GroupFoodsResult.safeParse(JSON.parse(text.slice(text.indexOf("{"), text.lastIndexOf("}") + 1)));
  } catch {
    parsed = undefined;
  }
  if (!parsed?.success) throw new EstimateError("Grouping came back in an unexpected shape.", 502);
  // Only names that were asked about, with a usable group name.
  const groups: Record<string, string> = {};
  for (const name of req.names) {
    const group = parsed.data.groups[name]?.trim();
    if (group && group.length <= 80) groups[name] = group;
  }
  console.log(`group-foods: ${response.modelVersion ?? "?"}, ${Object.keys(groups).length}/${req.names.length} grouped`);
  return { groups };
}

/** Mock mode: "no X" or "without X" takes 30% off and names the change, so the app's flow can be tested offline. */
function mockAdjust(req: AdjustRequest): AdjustResult {
  const scale = /\b(no|without|drained|less|half)\b/i.test(req.change) ? (/half/i.test(req.change) ? 0.5 : 0.7) : 1.2;
  const f = req.food;
  const r1 = (n: number) => Math.round(n * scale * 10) / 10;
  const removed = req.change.replace(/^(no|without)\s+/i, "").trim();
  return {
    food: {
      name: scale < 1 && /^(no|without)\s/i.test(req.change) ? `${f.name}, no ${removed}` : f.name,
      quantity: f.quantity,
      calories: Math.round(f.calories * scale),
      protein_g: r1(f.protein_g),
      carbs_g: r1(f.carbs_g),
      fat_g: r1(f.fat_g),
    },
    note: `Mock: ${scale < 1 ? "took" : "added"} ${Math.abs(Math.round(f.calories * (1 - scale)))} kcal for "${req.change}".`,
  };
}

type ModelRequest = Omit<Parameters<GoogleGenAI["models"]["generateContent"]>[0], "model">;

/**
 * Calls the main model; if Google is overloaded or the free quota is used up, waits a moment and
 * tries the backup model once. Thinking is set per model.
 */
async function callModel(request: ModelRequest, effort: "low" | "normal" = "normal"): Promise<GenerateContentResponse> {
  // NVIDIA's free model on OpenRouter first, when set up; Gemini takes over if it's out of quota, slow or failing.
  if (openRouterEnabled()) {
    try {
      return await callOpenRouter(request, effort);
    } catch (error) {
      const status = error instanceof OpenRouterError ? error.status : 0;
      const why = status ? `${status} ${(error as Error).message.slice(0, 80)}` : "timed out or unreachable";
      if (!process.env.GEMINI_API_KEY && !process.env.GOOGLE_API_KEY) {
        console.error(`OpenRouter ${why}, and no Gemini key to fall back to`);
        if (status === 429) throw new EstimateError("Busy right now, try again in a moment.", 429);
        throw new EstimateError("Leo's estimator is busy right now. Try again in a minute.", 502);
      }
      console.warn(`OpenRouter ${why}, using ${MODEL}`);
    }
  }
  const withThinking = (model: string) => ({
    ...request,
    model,
    config: { ...request.config, thinkingConfig: thinkingFor(model, effort) },
  });
  try {
    // Google is sometimes very slow; past this, the backup answers faster than waiting.
    const main = withThinking(MODEL);
    return await gemini().models.generateContent({ ...main, config: { ...main.config, abortSignal: AbortSignal.timeout(MAIN_TIMEOUT_MS) } });
  } catch (error) {
    const timedOut = error instanceof Error && /abort|timeout/i.test(`${error.name} ${error.message}`);
    const retry = timedOut || (error instanceof ApiError && [429, 500, 503, 504].includes(error.status));
    if (!retry || FALLBACK_MODEL === MODEL) throw error;
    console.warn(`${MODEL} ${timedOut ? "too slow" : `unavailable (${(error as ApiError).status})`}, trying ${FALLBACK_MODEL}`);
    if (!timedOut) await new Promise((resolve) => setTimeout(resolve, 1000));
    return await gemini().models.generateContent(withThinking(FALLBACK_MODEL));
  }
}
function gemini(): GoogleGenAI {
  const apiKey = process.env.GEMINI_API_KEY ?? process.env.GOOGLE_API_KEY;
  if (!apiKey) throw new EstimateError("The estimate service isn't set up yet.", 503);
  client ??= new GoogleGenAI({ apiKey });
  return client;
}

export async function estimate(req: EstimateRequest, onStage: (stage: Stage) => void): Promise<EstimateResult> {
  if (process.env.LEO_MOCK === "1") return mockEstimate(req, onStage);

  const started = Date.now();
  onStage("searching");
  // Edits are looked up too: the new text may name a different food, size or amount.
  const lookUp = Boolean(req.text?.trim());
  const [matches, web] = await Promise.all([
    lookUp ? databaseMatches(req.text!) : Promise.resolve([] as DatabaseMatch[]),
    lookUp ? searchWeb(req.text!.trim().slice(0, 120), req.location) : Promise.resolve([] as WebResult[]),
  ]);
  onStage("reading");
  const references = [
    web.length ? "Web search results:\n" + web.map((w, i) => `W${i + 1}. ${w.title} (${hostOf(w.url)}): ${w.snippet}`).join("\n") : "",
    matches.length ? "Database references:\n" + matches.map((m, i) => `R${i + 1}. ${m.line}`).join("\n") : "",
  ].filter(Boolean).join("\n\n");
  const parts: Part[] = [];
  if (req.image) parts.push({ inlineData: { mimeType: "image/jpeg", data: req.image } });
  parts.push({
    text: [
      req.text?.trim() ? `What I ate: ${req.text.trim()}` : "Estimate the meal in this photo.",
      req.previous ? previousNote(req.previous) : "",
      req.location
        ? `I'm in ${req.location}. Prefer nutrition published for that country: its supermarkets, its national food database, and local menus for restaurant, chain or café items.`
        : "",
      references,
      BIAS_NOTE[req.bias],
    ]
      .filter(Boolean)
      .join("\n\n"),
  });

  // If the answer isn't valid JSON, ask once more without tools.
  let response = await generate(parts, GOOGLE_SEARCH);
  onStage("calculating");
  let parsed = parseAnswer(response.text);
  let sources = await groundingSources(response);
  if (!parsed) {
    response = await generate(
      [...parts, { text: `Your previous answer was not valid JSON:\n${(response.text ?? "").slice(0, 4000)}\n\nAnswer again with only the JSON object.` }],
      false,
    );
    parsed = parseAnswer(response.text);
  }
  if (!parsed) throw new EstimateError("The estimate came back in an unexpected shape.", 502);
  // The results the model says it used come first. Labels are read loosely ("W1", "[W1]", "W1 - site").
  const cited: EstimateResult["sources"] = [];
  const usedWeb = new Set<number>();
  for (const entry of parsed.source_urls) {
    for (const [, kind, n] of entry.matchAll(/\b([WR])\s*(\d+)\b/gi)) {
      const index = Number(n) - 1;
      if (kind!.toUpperCase() === "W" && web[index]) {
        usedWeb.add(index);
        cited.push({ url: web[index]!.url, title: web[index]!.title || hostOf(web[index]!.url) });
      } else if (kind!.toUpperCase() === "R" && matches[index]?.url) {
        cited.push({ url: matches[index]!.url!, title: matches[index]!.sourceName });
      }
    }
    // A web address that is one of the results counts too; any other address is ignored.
    const byURL = web.findIndex((w) => entry.includes(w.url));
    if (byURL >= 0 && !usedWeb.has(byURL)) {
      usedWeb.add(byURL);
      cited.push({ url: web[byURL]!.url, title: web[byURL]!.title || hostOf(web[byURL]!.url) });
    }
  }
  // Then every other page Leo checked that is about this food and gives calorie figures, so the
  // user can see everything the estimate was weighed against.
  const words = (req.text ?? "")
    .toLowerCase()
    .split(/[^a-z0-9\u00c0-\u024f]+/)
    .filter((w) => w.length >= 3 && !["large", "small", "medium", "with", "and", "the", "regular"].includes(w));
  web.forEach((w, i) => {
    if (usedWeb.has(i)) return;
    const text = `${w.title} ${w.snippet}`.toLowerCase();
    const aboutThisFood = words.length === 0 || words.some((word) => text.includes(word));
    if (aboutThisFood && /\b(kcal|calories?|cal|energy)\b/i.test(w.snippet)) cited.push({ url: w.url, title: w.title || hostOf(w.url) });
  });
  sources = dedupeSources([...cited, ...sources]).slice(0, 10);
  // No meal text here: only what kind of answer came back, to check speed and sources.
  console.log(`estimate: ${response.modelVersion ?? "?"}, ${Date.now() - started} ms, ${web.length} web results, ${matches.length} db refs, ${parsed.source_urls.length} labels from the model, ${sources.length} shown (${sources.map((s) => hostOf(s.url)).join(", ")})`);
  return {
    title: parsed.title,
    tidy: parsed.tidy.trim(),
    description: parsed.description,
    reasoning: parsed.reasoning,
    confidence: Math.round(parsed.confidence),
    items: parsed.items,
    sources,
  };
}

const hostOf = (url: string) => {
  try {
    return new URL(url).hostname.replace(/^www\./, "");
  } catch {
    return url;
  }
};

type DatabaseMatch = { line: string; url?: string; sourceName: string };

/** A few close matches from the food databases, handed to the model as reference values. */
async function databaseMatches(text: string): Promise<DatabaseMatch[]> {
  const query = text.trim();
  if (query.length > 60) return [];
  const foods = await Promise.race([
    searchFoods(query, 6).catch(() => [] as Food[]),
    new Promise<Food[]>((resolve) => setTimeout(() => resolve([]), 2500)),
  ]);
  return foods.map((f) => {
    const m = f.perServing;
    const name = [f.brand, f.name].filter(Boolean).join(" ");
    const per100 = f.per100g ? `; per 100 g: ${f.per100g.calories} kcal` : "";
    const [kind, id] = f.id.split(/:(.*)/s);
    const url =
      kind === "usda" ? `https://fdc.nal.usda.gov/food-details/${id}/nutrients`
      : kind === "off" && /^\d+$/.test(id ?? "") ? `https://world.openfoodfacts.org/product/${id}`
      : undefined;
    const sourceName = kind === "usda" ? "USDA FoodData Central" : kind === "off" ? "Open Food Facts" : "FatSecret";
    return {
      line: `${name}, per ${f.serving}: ${m.calories} kcal, ${m.protein} g protein, ${m.carbs} g carbs, ${m.fat} g fat${per100} (${sourceName})`,
      url,
      sourceName,
    };
  });
}

async function generate(parts: Part[], withSearch: boolean): Promise<GenerateContentResponse> {
  try {
    return await callModel({
      contents: [{ role: "user", parts }],
      config: {
        systemInstruction: SYSTEM_PROMPT,
        temperature: 0.2,
        maxOutputTokens: 16384,
        ...(withSearch ? { tools: [{ googleSearch: {} }] } : {}),
      },
    });
  } catch (error) {
    if (error instanceof ApiError) {
      console.error(`Gemini ${error.status}: ${error.message}`);
      // Some models reject search or thinking settings: retry once with the plainest request.
      if (error.status === 400 && withSearch) return generatePlain(parts);
      if (error.status === 429) throw new EstimateError("Busy right now, try again in a moment.", 429);
      if (error.status === 400) throw new EstimateError("The request couldn't be processed.", 400);
      throw new EstimateError("Leo's estimator is busy right now. Try again in a minute.", 502);
    }
    throw error;
  }
}

async function generatePlain(parts: Part[]): Promise<GenerateContentResponse> {
  try {
    return await callModel({
      contents: [{ role: "user", parts }],
      config: { systemInstruction: SYSTEM_PROMPT, temperature: 0.2, maxOutputTokens: 8192 },
    });
  } catch (error) {
    if (error instanceof ApiError && error.status === 429) throw new EstimateError("Busy right now, try again in a moment.", 429);
    if (error instanceof ApiError) throw new EstimateError("The estimate service failed.", 502);
    throw error;
  }
}

/** Pulls the JSON object out of the answer, tolerating code fences or stray text around it. */
function parseAnswer(text: string | undefined): SubmittedEstimate | undefined {
  if (!text) return undefined;
  const start = text.indexOf("{");
  const end = text.lastIndexOf("}");
  if (start < 0 || end <= start) return undefined;
  try {
    const result = SubmittedEstimate.safeParse(JSON.parse(text.slice(start, end + 1)));
    return result.success ? result.data : undefined;
  } catch {
    return undefined;
  }
}

/**
 * The pages Google Search actually returned, so a source can never be made up. Google hands back
 * redirect links; each is followed once to get the real page address (or its site, as a fallback).
 */
async function groundingSources(response: GenerateContentResponse): Promise<EstimateResult["sources"]> {
  const chunks = (response.candidates?.[0]?.groundingMetadata?.groundingChunks ?? [])
    .map((c) => c.web)
    .filter((w): w is { uri: string; title?: string } => !!w?.uri)
    .slice(0, 10);
  const resolved = await Promise.all(chunks.map(async (w) => ({ url: await realURL(w.uri, w.title), title: w.title || "" })));
  return dedupeSources(resolved.filter((s): s is { url: string; title: string } => !!s.url));
}

async function realURL(uri: string, title: string | undefined): Promise<string | undefined> {
  const site = title && /^[a-z0-9.-]+\.[a-z]{2,}$/i.test(title) ? `https://${title}` : undefined;
  if (!uri.includes("grounding-api-redirect")) return uri;
  try {
    const res = await fetch(uri, { method: "HEAD", redirect: "manual", signal: AbortSignal.timeout(2500) });
    const location = res.headers.get("location");
    if (location && /^https?:\/\//.test(location)) return location;
  } catch {}
  return site;
}

/** One entry per site: the first (most relevant) page of each site is kept. */
function dedupeSources(sources: EstimateResult["sources"]): EstimateResult["sources"] {
  const seen = new Set<string>();
  return sources.filter((s) => {
    const site = hostOf(s.url);
    if (seen.has(site)) return false;
    seen.add(site);
    return true;
  });
}

/** Tells the model what the line said before the edit, so it only changes what the new text changes. */
function previousNote(previous: NonNullable<EstimateRequest["previous"]>): string {
  const items = previous.items
    .map((i) => `- ${i.name} (${i.quantity || "1 serving"}): ${i.calories} kcal, ${i.protein_g} g protein, ${i.carbs_g} g carbs, ${i.fat_g} g fat`)
    .join("\n");
  return `I edited this entry. Before, it said: "${previous.text}"
and you estimated:
${items || "(nothing)"}

The new text above is what I actually ate. Any amount, weight, size or count in it replaces what
was assumed before: for example, if it now says 300 g, use exactly 300 g and recalculate from
per-100 g values, even if the earlier estimate assumed another weight. Keep earlier values only for
foods the new text doesn't change. Rewrite the description and reasoning for the new text, and say
in the reasoning what changed.`;
}

type SubmittedEstimate = import("zod").infer<typeof SubmittedEstimate>;

const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** Rough stand-in for the model's tidy text in mock mode: drops weights and measures. */
export function mockTidy(text: string): string {
  const tidy = text
    .replace(/\b\d+(\.\d+)?\s*(g|gr|grams?|kg|ml|l|oz|cups?|tbsp|tsp)\b/gi, "")
    .replace(/\s+/g, " ")
    .replace(/\s+,/g, ",")
    .trim();
  return tidy.charAt(0).toUpperCase() + tidy.slice(1);
}

/** Canned answer so the app can be developed without API credentials (LEO_MOCK=1). */
async function mockEstimate(req: EstimateRequest, onStage: (stage: Stage) => void): Promise<EstimateResult> {
  for (const stage of ["searching", "reading", "calculating"] as const) {
    onStage(stage);
    await pause(900);
  }
  const label = req.text?.trim() || "Meal from photo";
  if (req.previous) {
    // Pretend the edit made the portion 20% bigger, so the app shows a recalculation.
    return {
      title: label.split(/\s+/).slice(0, 4).join(" "),
      tidy: mockTidy(label),
      description: `${label}. Updated from the earlier entry.`,
      reasoning: `Mock re-estimate (LEO_MOCK=1): started from the earlier entry "${req.previous.text}" and added 20% for testing.`,
      confidence: 80,
      items: req.previous.items.map((i) => ({
        ...i,
        calories: Math.round(i.calories * 1.2),
        protein_g: +(i.protein_g * 1.2).toFixed(1),
        carbs_g: +(i.carbs_g * 1.2).toFixed(1),
        fat_g: +(i.fat_g * 1.2).toFixed(1),
        confidence: "medium" as const,
      })),
      sources: [],
    };
  }
  return {
    title: label.split(/\s+/).slice(0, 4).join(" "),
    tidy: mockTidy(label),
    description: `${label}, one typical serving with a small side salad.`,
    reasoning:
      "Mock estimate (LEO_MOCK=1): fixed numbers for testing, not a real analysis. A real estimate explains which published values and portions it used.",
    confidence: 75,
    items: [
      { name: label.slice(0, 40), quantity: "1 serving", calories: 420, protein_g: 24, carbs_g: 45, fat_g: 15, confidence: "high" },
      { name: "Side salad", quantity: "1 small bowl", calories: 80, protein_g: 2, carbs_g: 6, fat_g: 5, confidence: "low" },
    ],
    sources: [
      { title: "FoodData Central", url: "https://fdc.nal.usda.gov/" },
      { title: "Open Food Facts", url: "https://world.openfoodfacts.org/" },
    ],
  };
}

/** For the health check: one tiny request, so a bad key or model shows up as an error message. */
export async function checkAI(): Promise<string> {
  try {
    // Gemini on its own (the backup), so this shows whether the fallback works.
    const response = await gemini().models.generateContent({
      model: MODEL,
      contents: "Reply with the single word: ok",
      config: { maxOutputTokens: 256, temperature: 0, thinkingConfig: thinkingFor(MODEL, "low") },
    });
    return response.text?.trim() ? "ok" : `empty reply (${response.candidates?.[0]?.finishReason ?? "no reason"})`;
  } catch (error) {
    return error instanceof ApiError ? `failed (${error.status})` : "failed";
  }
}

/** For the health check: the models this key can call (names only). */
export async function availableModels(): Promise<string[]> {
  const names: string[] = [];
  const pager = await gemini().models.list({ config: { pageSize: 100 } });
  for await (const m of pager) {
    if (m.supportedActions?.includes("generateContent") && m.name) names.push(m.name.replace(/^models\//, ""));
  }
  return names;
}

/** For the health check: one small searched question on a given model; how long, how many searches. */
export async function tryModel(model: string, search = true): Promise<string> {
  const started = Date.now();
  try {
    const r = await gemini().models.generateContent({
      model,
      contents: "How many calories are in a large persimmon? One sentence.",
      config: { ...(search ? { tools: [{ googleSearch: {} }] } : {}), maxOutputTokens: 2048, thinkingConfig: thinkingFor(model, "low") },
    });
    const meta = r.candidates?.[0]?.groundingMetadata;
    return `ok ${Date.now() - started} ms, ${meta?.webSearchQueries?.length ?? 0} searches, ${meta?.groundingChunks?.length ?? 0} pages`;
  } catch (error) {
    return error instanceof ApiError ? `failed ${error.status}: ${error.message.slice(0, 120)}` : `failed: ${(error as Error).message.slice(0, 80)}`;
  }
}
