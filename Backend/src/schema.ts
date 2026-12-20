import { z } from "zod";

/** What the app sends. Either text, an image, or both. */
export const EstimateRequest = z
  .object({
    text: z.string().max(2000).optional(),
    /** Base64 JPEG, already downsized by the app. */
    image: z.string().max(3_000_000).optional(),
    /** User preference for borderline portions. */
    bias: z.enum(["muchLower", "lower", "balanced", "higher", "muchHigher"]).default("balanced"),
    /** Town and region, e.g. "London, England", when the user allows it. Never coordinates. */
    location: z.string().max(100).optional(),
    /** Set when the user edited a line that was already estimated. */
    previous: z
      .object({
        text: z.string().max(2000),
        items: z
          .array(
            z.object({
              name: z.string().max(200),
              quantity: z.string().max(100),
              calories: z.number().nonnegative(),
              protein_g: z.number().nonnegative(),
              carbs_g: z.number().nonnegative(),
              fat_g: z.number().nonnegative(),
            }),
          )
          .max(30),
      })
      .optional(),
  })
  .refine((r) => (r.text?.trim().length ?? 0) > 0 || !!r.image, {
    message: "Send text, an image, or both.",
  });
export type EstimateRequest = z.infer<typeof EstimateRequest>;

const Item = z.object({
  name: z.string(),
  quantity: z.string(),
  calories: z.number().nonnegative(),
  protein_g: z.number().nonnegative(),
  carbs_g: z.number().nonnegative(),
  fat_g: z.number().nonnegative(),
  confidence: z.enum(["low", "medium", "high"]),
});

const Source = z.object({ title: z.string(), url: z.string().url() });

/** What the app gets back. */
export const EstimateResult = z.object({
  title: z.string(),
  /** The user's entry rewritten to read cleanly (no weights or filler); shown when "Tidy Up Entries" is on. */
  tidy: z.string().default(""),
  /** One or two sentences on what was logged: the food, brand and portion. */
  description: z.string(),
  reasoning: z.string(),
  /** 0-100: how sure Leo is about the whole meal. */
  confidence: z.number().int().min(0).max(100),
  items: z.array(Item),
  /** Web pages the numbers came from (empty for general knowledge). */
  sources: z.array(Source),
});
export type EstimateResult = z.infer<typeof EstimateResult>;

/** The JSON the model answers with. */
export const SubmittedEstimate = z.object({
  title: z.string(),
  tidy: z.string().default(""),
  description: z.string(),
  reasoning: z.string(),
  confidence: z.number().min(0).max(100),
  items: z.array(Item),
  source_urls: z.array(z.string()).default([]),
});

/** How a line is tidied for display. Shared by the estimate and the text-only /api/tidy. */
export const TIDY_RULES =
  "The user's entry rewritten so it is quick to read, in their language: every food they mentioned, in their order, joined naturally (commas, 'and', 'with'). Fix spelling and capitalise the first letter. Drop weights and measures (grams, ml, oz, cups, tbsp), calorie or macro numbers, and filler ('I had', 'for lunch', 'like', 'about'). Keep brands, cooking style and simple counts such as '2 eggs'. Never add a food that isn't there, and never say the same food or detail twice. No full stop at the end.";

/**
 * POST /api/tidy: up to 30 lines to tidy. For a photo line, `foods[i]` lists what its estimate
 * recognised in the photo, so the wording can name what's actually on the plate.
 */
export const TidyRequest = z.object({
  texts: z.array(z.string().max(1000)).min(1).max(30),
  foods: z.array(z.array(z.string().max(200)).max(30)).max(30).optional(),
});

const AdjustFood = z.object({
  name: z.string().max(200),
  quantity: z.string().max(100),
  calories: z.number().nonnegative().max(20000),
  protein_g: z.number().nonnegative().max(2000),
  carbs_g: z.number().nonnegative().max(2000),
  fat_g: z.number().nonnegative().max(2000),
});

/**
 * POST /api/adjust: one food and a change described in words ("no syrup", "made with skimmed
 * milk", "double portion"). The answer is the same food with the change applied.
 */
export const AdjustRequest = z.object({
  food: AdjustFood,
  change: z.string().trim().min(1).max(300),
  location: z.string().max(100).optional(),
});
export type AdjustRequest = z.infer<typeof AdjustRequest>;

export const AdjustResult = z.object({
  food: AdjustFood,
  /** One short sentence on what changed, shown under the field. */
  note: z.string().max(300).default(""),
});
export type AdjustResult = z.infer<typeof AdjustResult>;

/**
 * POST /api/analyze: a digest of the user's journal for one period (totals, goals, weight, foods),
 * built by the app. The answer is a short headline and a few recommendations.
 */
export const AnalyzeRequest = z.object({
  /** "Today", "This week", "December 2026"… */
  period: z.string().trim().min(1).max(60),
  /** Compact JSON the app builds; never photos. */
  digest: z.string().min(2).max(24000),
});
export type AnalyzeRequest = z.infer<typeof AnalyzeRequest>;

export const AnalyzeResult = z.object({
  headline: z.string().max(300),
  tips: z.array(z.object({
    kind: z.enum(["good", "improve", "tip"]).catch("tip"),
    title: z.string().max(120),
    detail: z.string().max(500),
  })).max(6),
});
export type AnalyzeResult = z.infer<typeof AnalyzeResult>;

/**
 * POST /api/group-foods: food names from the journal, and group names already in use. The answer
 * maps each name to one group, so "oat latte" and "latte with oat milk" count as one food.
 */
export const GroupFoodsRequest = z.object({
  names: z.array(z.string().trim().min(1).max(120)).min(1).max(150),
  known: z.array(z.string().trim().min(1).max(80)).max(200).default([]),
});
export type GroupFoodsRequest = z.infer<typeof GroupFoodsRequest>;

export const GroupFoodsResult = z.object({
  groups: z.record(z.string(), z.string()),
});
export type GroupFoodsResult = z.infer<typeof GroupFoodsResult>;

/** Shape of the answer, shown to the model in the prompt. */
export const submitEstimateSchema = {
  type: "object",
  properties: {
    title: { type: "string", description: "Short label for the meal, 2-5 words, in the user's language." },
    tidy: {
      type: "string",
      description: TIDY_RULES + " For a photo: Name the meal as a whole in a few plain words, the way a person would say it (for example \"Breakfast plate with juice\", \"Chicken salad\", \"Pasta bolognese\"), not a list of every item on the plate. Six words at most; keep a detail from the user's text only if it matters, such as \"half portion\".",
    },
    description: {
      type: "string",
      description:
        "1-2 plain sentences describing what was eaten: the food, brand if known, and the portion you assumed with its weight in grams. No calorie numbers.",
    },
    reasoning: {
      type: "string",
      description:
        "3-5 sentences to the user: which sources you used and how they compared, the weight you assumed and the typical range, and anything notable about the food.",
    },
    confidence: {
      type: "integer",
      description: "0-100. High (75+) when official or database values matched the exact item; low when portions are guessed.",
    },
    items: {
      type: "array",
      items: {
        type: "object",
        properties: {
          name: { type: "string" },
          quantity: { type: "string", description: "Human portion, e.g. '1 cup', '2 slices', '150 g'." },
          calories: { type: "number" },
          protein_g: { type: "number" },
          carbs_g: { type: "number" },
          fat_g: { type: "number" },
          confidence: { type: "string", enum: ["low", "medium", "high"] },
        },
        required: ["name", "quantity", "calories", "protein_g", "carbs_g", "fat_g", "confidence"],
        additionalProperties: false,
      },
    },
    source_urls: {
      type: "array",
      items: { type: "string" },
      description: "R-labels (e.g. \"R1\") of the database references you used. Empty if none.",
    },
  },
  required: ["title", "tidy", "description", "reasoning", "confidence", "items", "source_urls"],
  additionalProperties: false,
} as const;
