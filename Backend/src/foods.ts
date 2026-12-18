import { readCache, writeCache } from "./cache.js";
import { requireCaller } from "./auth.js";
import { HttpError, json } from "./http.js";

/*
 * Free food databases, searched in parallel and cached in Postgres so the same lookup is only
 * made once for everyone:
 *   Open Food Facts: packaged foods worldwide, barcodes. No key.
 *   USDA FoodData Central: generic and US branded foods. USDA_API_KEY (DEMO_KEY works, 50 a day).
 *   FatSecret (optional): FATSECRET_CLIENT_ID and FATSECRET_CLIENT_SECRET. The free plan is US
 *   data only, has no barcodes, and only answers from server IP addresses registered with it.
 */

export type Macros = { calories: number; protein: number; carbs: number; fat: number };

export type Food = {
  id: string;
  source: "openfoodfacts" | "usda" | "fatsecret";
  name: string;
  brand?: string;
  barcode?: string;
  /** Human serving, e.g. "1 bar (40 g)", or "100 g" when no serving is published. */
  serving: string;
  servingGrams?: number;
  perServing: Macros;
  per100g?: Macros;
  /** This food's page at its source, so people can check the numbers. */
  url?: string;
  /** Extra label data, filled for barcode lookups. */
  details?: FoodDetails;
  /** Every database that knows this barcode, the one used first. */
  references?: FoodReference[];
  /** Every serving size the databases publish for this barcode, in grams (ml for drinks). */
  servings?: Serving[];
  /** Internal: every serving one database publishes, before merging. */
  servingOptions?: { name: string; grams: number }[];
};

export type Serving = { name: string; grams: number; source: Food["source"] };

export type FoodDetails = {
  quantity?: string;
  ingredients?: string;
  nutriscore?: string;
  nova?: number;
  categories?: string;
  countries?: string;
  imageUrl?: string;
  /** Per 100 g: sugars, fibre, saturated fat and salt in grams, when published. */
  sugars?: number;
  fiber?: number;
  saturatedFat?: number;
  salt?: number;
  /** When the source last changed this product, YYYY-MM-DD. */
  updated?: string;
};

export type FoodReference = {
  source: Food["source"];
  name: string;
  url?: string;
  per100g?: Macros;
};

const USER_AGENT = "Leo Food Journal/1.0 (food diary app)";
const TIMEOUT_MS = 4500;

const DAY = 24 * 60 * 60;

// MARK: Routes

/** GET /api/foods/search?q=… */
export async function searchFoodsRoute(request: Request): Promise<Response> {
  await requireCaller(request);
  const query = normalize(new URL(request.url).searchParams.get("q") ?? "");
  if (query.length < 2) return json(200, { foods: [] });
  if (query.length > 100) throw new HttpError(400, "Search is too long.");
  return json(200, { foods: await searchFoods(query) });
}

/** GET /api/foods/barcode/:code */
export async function barcodeRoute(request: Request, raw: string): Promise<Response> {
  await requireCaller(request);
  const code = raw.replace(/\D/g, "");
  if (code.length < 6 || code.length > 14) throw new HttpError(400, "Invalid barcode.");
  const food = await lookupBarcode(code);
  if (!food) throw new HttpError(404, "Product not found.");
  return json(200, { food });
}

// MARK: Search and barcode

export async function searchFoods(query: string, limit = 20): Promise<Food[]> {
  const key = `search:${normalize(query)}`;
  const saved = await readCache<Food[]>(key);
  if (saved) return saved.slice(0, limit);
  const settled = await Promise.allSettled([fatSecretSearch(query), usdaSearch(query), offSearch(query)]);
  const all = settled.flatMap((r) => (r.status === "fulfilled" ? r.value : []));
  const failed = settled.filter((r) => r.status === "rejected");
  for (const r of failed) console.warn("food search:", String((r as PromiseRejectedResult).reason).slice(0, 200));
  const foods = rank(dedupe(all), query).slice(0, 20);
  // Keep full answers for a week; when a database was down, only briefly, so it's asked again soon.
  await writeCache(key, foods, failed.length ? 10 * 60 : foods.length ? 7 * DAY : 6 * 60 * 60);
  return foods.slice(0, limit);
}

export async function lookupBarcode(code: string): Promise<Food | undefined> {
  const key = `barcode:v3:${code.padStart(13, "0")}`;
  const saved = await readCache<Food | null>(key);
  if (saved !== undefined) return saved ?? undefined;
  // Ask every database at once, use the first in order of how complete its barcode data is,
  // and list the others as references so people can compare.
  const settled = await Promise.allSettled([offBarcode(code), usdaBarcode(code), fatSecretBarcode(code)]);
  const failed = settled.filter((r) => r.status === "rejected");
  for (const r of failed) console.warn("barcode:", String((r as PromiseRejectedResult).reason).slice(0, 200));
  const found = settled.flatMap((r) => (r.status === "fulfilled" && r.value ? [r.value] : []));
  const food = found[0];
  if (!food) {
    await writeCache(key, null, failed.length ? 10 * 60 : DAY);
    return undefined;
  }
  const result: Food = {
    ...food,
    servingOptions: undefined,
    servings: collectServings(found),
    references: found.map((f) => ({ source: f.source, name: f.brand && !f.name.toLowerCase().includes(f.brand.toLowerCase()) ? `${f.brand} ${f.name}` : f.name, url: f.url, per100g: f.per100g })),
  };
  await writeCache(key, result, failed.length ? 60 * 60 : 30 * DAY);
  return result;
}

/** Unique serving sizes across databases: by gram weight, the first name kept. */
function collectServings(foods: Food[]): Serving[] {
  const list: Serving[] = [];
  for (const f of foods) {
    const options = f.servingOptions ?? (f.servingGrams && f.serving !== "100 g" ? [{ name: f.serving, grams: f.servingGrams }] : []);
    for (const o of options) {
      if (!(o.grams > 0) || Math.abs(o.grams - 100) < 0.5) continue;
      if (list.some((s) => Math.abs(s.grams - o.grams) < 0.5)) continue;
      list.push({ name: o.name, grams: round(o.grams), source: f.source });
    }
  }
  return list.slice(0, 8);
}

// MARK: Open Food Facts

const OFF_FIELDS = "code,product_name,brands,serving_size,serving_quantity,nutriments";

const OFF_DETAIL_FIELDS = `${OFF_FIELDS},quantity,ingredients_text,ingredients_text_en,nutriscore_grade,nova_group,categories,countries,image_front_small_url,image_front_url,last_modified_t`;

async function offBarcode(code: string): Promise<Food | undefined> {
  const data = await fetchJSON(`https://world.openfoodfacts.org/api/v2/product/${code}.json?fields=${OFF_DETAIL_FIELDS}`);
  if (data?.status !== 1 || !data.product) return undefined;
  const food = offFood(data.product, code);
  if (!food) return undefined;
  const p = data.product;
  const n = p.nutriments ?? {};
  const grams = (key: string) => {
    const v = Number(n[`${key}_100g`]);
    return Number.isFinite(v) && v >= 0 ? round(v) : undefined;
  };
  const text = (v: unknown, max = 600) => {
    const t = String(v ?? "").replace(/\s+/g, " ").replace(/_/g, "").trim();
    return t ? (t.length > max ? t.slice(0, max - 1) + "…" : t) : undefined;
  };
  const grade = String(p.nutriscore_grade ?? "").toLowerCase();
  const nova = Number(p.nova_group);
  const modified = Number(p.last_modified_t);
  food.details = compact({
    quantity: text(p.quantity, 60),
    ingredients: text(p.ingredients_text_en || p.ingredients_text),
    nutriscore: /^[a-e]$/.test(grade) ? grade : undefined,
    nova: nova >= 1 && nova <= 4 ? nova : undefined,
    categories: text(String(p.categories ?? "").split(",").slice(-3).map((c) => c.trim().replace(/^[a-z]{2}:/, "")).join(", "), 120),
    countries: text(String(p.countries ?? "").split(",").map((c) => c.trim().replace(/^[a-z]{2}:/, "")).slice(0, 5).join(", "), 120),
    imageUrl: p.image_front_small_url || p.image_front_url || undefined,
    sugars: grams("sugars"),
    fiber: grams("fiber"),
    saturatedFat: grams("saturated-fat"),
    salt: grams("salt"),
    updated: Number.isFinite(modified) && modified > 0 ? new Date(modified * 1000).toISOString().slice(0, 10) : undefined,
  });
  return food;
}

function compact<T extends Record<string, unknown>>(o: T): T {
  return Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined && v !== "")) as T;
}

async function offSearch(query: string): Promise<Food[]> {
  // Open Food Facts' search service (the older cgi search is often overloaded).
  const url = `https://search.openfoodfacts.org/search?q=${encodeURIComponent(query)}&page_size=12&fields=${OFF_FIELDS}`;
  const data = await fetchJSON(url);
  return ((data?.hits ?? []) as unknown[]).map((p) => offFood(p)).filter((f): f is Food => !!f);
}

function offFood(product: any, barcode?: string): Food | undefined {
  const n = product?.nutriments ?? {};
  const num = (v: unknown) => (typeof v === "number" ? v : typeof v === "string" && v.trim() ? Number(v) : NaN);
  const macros = (suffix: string): Macros | undefined => {
    let calories = num(n[`energy-kcal_${suffix}`]);
    if (!Number.isFinite(calories)) calories = num(n[`energy_${suffix}`]) / 4.184; // kJ
    if (!Number.isFinite(calories)) return undefined;
    return clean({
      calories,
      protein: num(n[`proteins_${suffix}`]),
      carbs: num(n[`carbohydrates_${suffix}`]),
      fat: num(n[`fat_${suffix}`]),
    });
  };
  const name = String(product?.product_name ?? "").trim();
  const per100g = macros("100g");
  const perServingRaw = macros("serving");
  if (!name || (!per100g && !perServingRaw)) return undefined;
  const quantity = num(product?.serving_quantity);
  // Servings of a gram or two are data-entry mistakes; fall back to 100 g.
  const servingGrams = Number.isFinite(quantity) && quantity >= 5 ? quantity : NaN;
  const servingText = String(product?.serving_size ?? "").trim();
  const perServing =
    (Number.isFinite(servingGrams) ? perServingRaw : undefined) ?? (per100g && Number.isFinite(servingGrams) && servingGrams > 0 ? scale(per100g, servingGrams / 100) : undefined);
  if (!plausible(per100g ?? perServing)) return undefined;
  const code = barcode ?? (String(product?.code ?? "") || undefined);
  return {
    id: `off:${code ?? name}`,
    source: "openfoodfacts",
    name,
    brand: offBrand(product?.brands),
    barcode: code,
    serving: perServing ? servingText || "1 serving" : "100 g",
    servingGrams: perServing ? (Number.isFinite(servingGrams) ? servingGrams : undefined) : 100,
    perServing: perServing ?? per100g!,
    per100g,
    url: code ? `https://world.openfoodfacts.org/product/${code}` : undefined,
  };
}

/** Brands come as "Tesco, Tesco Finest", ["xx:tesco"] (search service) or similar. */
function offBrand(raw: unknown): string | undefined {
  const first = Array.isArray(raw) ? raw[0] : String(raw ?? "").split(",")[0];
  const text = String(first ?? "").replace(/^[a-z]{2}:/, "").trim();
  return text ? text.replace(/(^|\s|-)(\p{Ll})/gu, (_, a, b) => a + b.toUpperCase()) : undefined;
}

/** Drops entries whose macros can't add up to their calories (common in crowd-sourced data). */
function plausible(m: Macros | undefined): boolean {
  if (!m) return false;
  const fromMacros = 4 * m.protein + 4 * m.carbs + 9 * m.fat;
  if (m.calories === 0) return fromMacros < 5;
  if (fromMacros === 0) return m.calories < 60; // drinks with sweeteners, or missing macros on small items
  return fromMacros <= m.calories * 1.6 + 20 && fromMacros >= m.calories * 0.4 - 20;
}

// MARK: USDA FoodData Central

const usdaKey = () => process.env.USDA_API_KEY ?? "DEMO_KEY";

async function usdaSearch(query: string, dataTypes = "Foundation,SR Legacy,Survey (FNDDS),Branded", pageSize = 12): Promise<Food[]> {
  // USDA wants the commas between food types left as they are.
  const types = dataTypes.split(",").map(encodeURIComponent).join(",");
  const url = `https://api.nal.usda.gov/fdc/v1/foods/search?api_key=${usdaKey()}&query=${encodeURIComponent(query)}&pageSize=${pageSize}&dataType=${types}`;
  const data = await fetchJSON(url);
  return ((data?.foods ?? []) as unknown[]).map(usdaFood).filter((f): f is Food => !!f);
}

async function usdaBarcode(code: string): Promise<Food | undefined> {
  const foods = await usdaSearch(code, "Branded", 5);
  const want = code.replace(/^0+/, "");
  return foods.find((f) => f.barcode?.replace(/^0+/, "") === want);
}

function usdaFood(food: any): Food | undefined {
  const nutrients: any[] = food?.foodNutrients ?? [];
  const value = (...ids: number[]) => {
    for (const id of ids) {
      const hit = nutrients.find((n) => n.nutrientId === id);
      if (hit && typeof hit.value === "number") return hit.value;
    }
    return NaN;
  };
  // Values are per 100 g (per 100 ml for drinks).
  const per100g = clean({
    calories: value(1008, 2047, 2048),
    protein: value(1003),
    carbs: value(1005, 1050),
    fat: value(1004, 1085),
  });
  if (!Number.isFinite(value(1008, 2047, 2048))) return undefined;
  const name = titleCase(String(food?.description ?? "").trim());
  if (!name) return undefined;
  const servingSize = Number(food?.servingSize);
  const unit = String(food?.servingSizeUnit ?? "").toLowerCase();
  const hasServing = Number.isFinite(servingSize) && servingSize > 0 && (unit === "g" || unit === "ml");
  const household = String(food?.householdServingFullText ?? "").trim().toLowerCase();
  return {
    id: `usda:${food.fdcId}`,
    source: "usda",
    name,
    brand: titleCase(String(food?.brandName || food?.brandOwner || "").trim()) || undefined,
    barcode: food?.gtinUpc || undefined,
    serving: hasServing ? `${household ? household + " " : ""}(${round(servingSize)} ${unit})`.trim() : "100 g",
    servingGrams: hasServing ? servingSize : 100,
    perServing: hasServing ? scale(per100g, servingSize / 100) : per100g,
    per100g,
    url: food?.fdcId ? `https://fdc.nal.usda.gov/food-details/${food.fdcId}/nutrients` : undefined,
    details: usdaDetails(food, value),
  };
}

function usdaDetails(food: any, value: (...ids: number[]) => number): FoodDetails | undefined {
  if (food?.dataType !== "Branded") return undefined;
  const grams = (id: number) => {
    const v = value(id);
    return Number.isFinite(v) && v >= 0 ? round(v) : undefined;
  };
  const sodium = value(1093); // mg per 100 g
  const ingredients = String(food?.ingredients ?? "").trim();
  const date = String(food?.modifiedDate ?? food?.publishedDate ?? "").slice(0, 10);
  const details = compact({
    quantity: String(food?.packageWeight ?? "").trim() || undefined,
    ingredients: ingredients ? titleCase(ingredients).slice(0, 600) : undefined,
    categories: String(food?.brandedFoodCategory ?? "").trim() || undefined,
    countries: String(food?.marketCountry ?? "").trim() || undefined,
    sugars: grams(2000),
    fiber: grams(1079),
    saturatedFat: grams(1258),
    salt: Number.isFinite(sodium) && sodium >= 0 ? round((sodium * 2.5) / 1000) : undefined,
    updated: /^\d{4}-\d{2}-\d{2}$/.test(date) ? date : undefined,
  } as FoodDetails);
  return Object.keys(details).length ? details : undefined;
}

// MARK: FatSecret (optional)

let fatSecretToken: { value: string; expires: number } | undefined;

async function fatSecretAuth(): Promise<string | undefined> {
  const id = process.env.FATSECRET_CLIENT_ID;
  const secret = process.env.FATSECRET_CLIENT_SECRET;
  if (!id || !secret) return undefined;
  if (fatSecretToken && fatSecretToken.expires > Date.now() + 60_000) return fatSecretToken.value;
  const response = await fetchWithTimeout("https://oauth.fatsecret.com/connect/token", {
    method: "POST",
    headers: {
      authorization: `Basic ${Buffer.from(`${id}:${secret}`).toString("base64")}`,
      "content-type": "application/x-www-form-urlencoded",
    },
    body: `grant_type=client_credentials&scope=${encodeURIComponent(process.env.FATSECRET_SCOPE ?? "basic")}`,
  });
  if (!response.ok) throw new Error(`FatSecret token ${response.status}`);
  const body = (await response.json()) as { access_token: string; expires_in: number };
  fatSecretToken = { value: body.access_token, expires: Date.now() + body.expires_in * 1000 };
  return fatSecretToken.value;
}

async function fatSecretCall(params: Record<string, string>): Promise<any> {
  const token = await fatSecretAuth();
  if (!token) return undefined;
  const query = new URLSearchParams({ ...params, format: "json" });
  const data = await fetchJSON(`https://platform.fatsecret.com/rest/server.api?${query}`, {
    authorization: `Bearer ${token}`,
  });
  if (data?.error) throw new Error(`FatSecret: ${data.error.message ?? data.error.code}`);
  return data;
}

async function fatSecretSearch(query: string): Promise<Food[]> {
  const data = await fatSecretCall({ method: "foods.search", search_expression: query, max_results: "12" });
  const list = data?.foods?.food;
  const foods: any[] = Array.isArray(list) ? list : list ? [list] : [];
  return foods.map(fatSecretSummary).filter((f): f is Food => !!f);
}

/** Search results carry a summary like "Per 1 medium - Calories: 105kcal | Fat: 0.39g | Carbs: 26.95g | Protein: 1.29g". */
function fatSecretSummary(food: any): Food | undefined {
  const text = String(food?.food_description ?? "");
  const match = (label: string) => Number(text.match(new RegExp(`${label}:\\s*([\\d.]+)`))?.[1]);
  const serving = text.match(/^Per\s+(.+?)\s+-/)?.[1]?.trim();
  const calories = match("Calories");
  if (!serving || !Number.isFinite(calories)) return undefined;
  const perServing = clean({ calories, protein: match("Protein"), carbs: match("Carbs"), fat: match("Fat") });
  const grams = serving.match(/^([\d.]+)\s*g$/)?.[1];
  return {
    id: `fatsecret:${food.food_id}`,
    source: "fatsecret",
    name: String(food.food_name ?? "").trim(),
    brand: food.brand_name ? String(food.brand_name) : undefined,
    serving,
    servingGrams: grams ? Number(grams) : undefined,
    perServing,
    per100g: grams ? scale(perServing, 100 / Number(grams)) : undefined,
  };
}

async function fatSecretBarcode(code: string): Promise<Food | undefined> {
  // Barcodes need FatSecret's Premier plan (Premier Free for small start-ups): set FATSECRET_SCOPE="basic barcode".
  if (!(process.env.FATSECRET_SCOPE ?? "").includes("barcode")) return undefined;
  const found = await fatSecretCall({ method: "food.find_id_for_barcode", barcode: code.padStart(13, "0") });
  const id = found?.food_id?.value;
  if (!id) return undefined;
  const data = await fatSecretCall({ method: "food.get.v2", food_id: String(id) });
  const food = data?.food;
  const list = food?.servings?.serving;
  const servings: any[] = Array.isArray(list) ? list : list ? [list] : [];
  const s = servings.find((x) => x.is_default === "1") ?? servings[0];
  if (!food || !s) return undefined;
  const grams = s.metric_serving_unit === "g" ? Number(s.metric_serving_amount) : undefined;
  const perServing = clean({ calories: Number(s.calories), protein: Number(s.protein), carbs: Number(s.carbohydrate), fat: Number(s.fat) });
  const servingOptions = servings
    .filter((x) => (x.metric_serving_unit === "g" || x.metric_serving_unit === "ml") && Number(x.metric_serving_amount) > 0)
    .map((x) => ({ name: String(x.serving_description ?? "1 serving"), grams: Number(x.metric_serving_amount) }));
  return {
    servingOptions,
    id: `fatsecret:${food.food_id}`,
    source: "fatsecret",
    name: String(food.food_name),
    brand: food.brand_name ? String(food.brand_name) : undefined,
    barcode: code,
    url: food.food_url ? String(food.food_url) : undefined,
    serving: String(s.serving_description ?? "1 serving"),
    servingGrams: grams,
    perServing,
    per100g: grams ? scale(perServing, 100 / grams) : undefined,
  };
}

// MARK: Helpers

async function fetchWithTimeout(url: string, init: RequestInit = {}): Promise<Response> {
  return fetch(url, {
    ...init,
    headers: { "user-agent": USER_AGENT, ...(init.headers as Record<string, string>) },
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
}

async function fetchJSON(url: string, headers: Record<string, string> = {}): Promise<any> {
  const response = await fetchWithTimeout(url, { headers });
  if (response.status === 404) return undefined;
  if (!response.ok) throw new Error(`${new URL(url).hostname} ${response.status}`);
  return response.json();
}

export function normalize(text: string): string {
  return text.toLowerCase().normalize("NFKC").replace(/\s+/g, " ").replace(/[.!?,;:]+$/, "").trim();
}

const round = (n: number) => Math.round(n * 10) / 10;

function clean(m: Macros): Macros {
  const fix = (n: number) => (Number.isFinite(n) && n >= 0 ? round(n) : 0);
  return { calories: Math.round(Number.isFinite(m.calories) ? m.calories : 0), protein: fix(m.protein), carbs: fix(m.carbs), fat: fix(m.fat) };
}

function scale(m: Macros, factor: number): Macros {
  return clean({ calories: m.calories * factor, protein: m.protein * factor, carbs: m.carbs * factor, fat: m.fat * factor });
}

function titleCase(text: string): string {
  // USDA writes many names in capitals.
  if (text !== text.toUpperCase()) return text;
  return text.toLowerCase().replace(/(^|[\s(-])(\p{L})/gu, (_, a, b) => a + b.toUpperCase());
}

function dedupe(foods: Food[]): Food[] {
  const seen = new Set<string>();
  return foods.filter((f) => {
    const key = `${normalize(f.brand ?? "")}|${normalize(f.name)}|${f.perServing.calories}`;
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

/** Closest names first; generic foods before branded ones when the query names no brand. */
function rank(foods: Food[], query: string): Food[] {
  const words = normalize(query).split(" ").filter(Boolean);
  const score = (f: Food) => {
    const name = normalize(`${f.brand ?? ""} ${f.name}`);
    let s = words.filter((w) => name.includes(w)).length / Math.max(words.length, 1);
    if (normalize(f.name) === normalize(query)) s += 1;
    if (normalize(f.name).startsWith(words[0] ?? "")) s += 0.3;
    if (!f.brand) s += 0.2;
    if (f.source === "usda" && !f.brand) s += 0.1;
    s -= Math.min(name.length, 120) / 600;
    return s;
  };
  return foods.map((f) => ({ f, s: score(f) })).sort((a, b) => b.s - a.s).map((x) => x.f);
}

/** For the health check: whether each food database answers right now. */
export async function checkFoodSources(): Promise<Record<string, string>> {
  const probe = async (search: () => Promise<Food[]>) => {
    try {
      return (await search()).length > 0 ? "ok" : "no results";
    } catch (error) {
      return `failed (${(error as Error).message.slice(0, 60)})`;
    }
  };
  const [usda, openFoodFacts] = await Promise.all([probe(() => usdaSearch("banana", "Foundation", 1)), probe(() => offSearch("banana"))]);
  return { usda_reply: usda, open_food_facts_reply: openFoodFacts };
}
