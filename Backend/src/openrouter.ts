import { GenerateContentResponse, type Content, type Part } from "@google/genai";

/**
 * NVIDIA's free Nemotron models through OpenRouter, tried before Gemini when OPENROUTER_API_KEY is set.
 *
 * Free limits (OpenRouter, Dec 2026): 20 requests a minute, and 50 a day for the whole server unless
 * the account has ever bought 10 credits (then 1,000 a day). NVIDIA logs free-endpoint prompts to
 * improve its products. When OpenRouter is out of quota, slow or failing, Leo falls back to Gemini.
 */
const URL_BASE = process.env.LEO_OPENROUTER_URL ?? "https://openrouter.ai/api/v1";
/** Text-only lines: the fast text model. */
export const OPENROUTER_TEXT_MODEL = process.env.LEO_OPENROUTER_MODEL ?? "nvidia/nemotron-3.5-lightning:free";
/** Lines with a photo need a model that can see. */
export const OPENROUTER_VISION_MODEL = process.env.LEO_OPENROUTER_VISION_MODEL ?? "nvidia/nemotron-3.5-super-vl:free";
const TIMEOUT_MS = Number(process.env.LEO_OPENROUTER_TIMEOUT_MS ?? 15_000);

export const openRouterEnabled = () => Boolean(process.env.OPENROUTER_API_KEY) && process.env.LEO_OPENROUTER !== "off";

export class OpenRouterError extends Error {
  constructor(message: string, readonly status: number) {
    super(message);
  }
}

type Request = {
  contents?: unknown;
  config?: { systemInstruction?: unknown; temperature?: number; maxOutputTokens?: number };
};

type ContentPart =
  | { type: "text"; text: string }
  | { type: "image_url"; image_url: { url: string } };

/** Gemini-style parts to OpenAI-style chat content. */
function toContent(parts: Part[]): ContentPart[] {
  const out: ContentPart[] = [];
  for (const part of parts) {
    if (part.text) out.push({ type: "text", text: part.text });
    else if (part.inlineData?.data) {
      out.push({ type: "image_url", image_url: { url: `data:${part.inlineData.mimeType ?? "image/jpeg"};base64,${part.inlineData.data}` } });
    }
  }
  return out;
}

/**
 * Sends a Gemini-shaped request to OpenRouter and returns a Gemini-shaped response, so the rest of
 * the estimator (response.text, response.modelVersion) works unchanged.
 */
export async function callOpenRouter(request: Request, effort: "low" | "normal"): Promise<GenerateContentResponse> {
  const contents = (Array.isArray(request.contents) ? request.contents : []) as Content[];
  const parts = contents.flatMap((c) => c.parts ?? []);
  const hasImage = parts.some((p) => p.inlineData?.data);
  const model = hasImage ? OPENROUTER_VISION_MODEL : OPENROUTER_TEXT_MODEL;
  const system = typeof request.config?.systemInstruction === "string" ? request.config.systemInstruction : undefined;

  const body: Record<string, unknown> = {
    model,
    messages: [...(system ? [{ role: "system", content: system }] : []), { role: "user", content: toContent(parts) }],
    temperature: request.config?.temperature ?? 0.2,
    max_tokens: Math.min(request.config?.maxOutputTokens ?? 8192, 8192),
    // Little or no thinking: these answers need to be quick, and the prompt already lays out the steps.
    reasoning: { effort: effort === "low" ? "minimal" : "low", exclude: true },
  };

  const send = async (payload: Record<string, unknown>) => {
    const response = await fetch(`${URL_BASE}/chat/completions`, {
      method: "POST",
      headers: {
        authorization: `Bearer ${process.env.OPENROUTER_API_KEY}`,
        "content-type": "application/json",
        "x-title": "Leo",
      },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    const data = (await response.json().catch(() => ({}))) as {
      model?: string;
      error?: { message?: string; code?: number };
      choices?: { finish_reason?: string; message?: { content?: string | null; reasoning?: string | null } }[];
    };
    const status = data.error?.code ?? (response.ok ? 200 : response.status);
    if (!response.ok || data.error) throw new OpenRouterError(data.error?.message ?? `HTTP ${response.status}`, status);
    return data;
  };

  let data;
  try {
    data = await send(body);
  } catch (error) {
    // Some free endpoints reject reasoning settings: try once without them.
    if (!(error instanceof OpenRouterError) || error.status !== 400) throw error;
    const { reasoning: _, ...plain } = body;
    data = await send(plain);
  }
  const choice = data.choices?.[0];
  const text = choice?.message?.content?.trim();
  // An empty answer usually means the model spent its whole token allowance thinking.
  if (!text) throw new OpenRouterError(`Empty answer (finish: ${choice?.finish_reason ?? "?"}, model: ${data.model ?? model})`, 502);

  const result = new GenerateContentResponse();
  result.candidates = [{ content: { role: "model", parts: [{ text }] } }];
  result.modelVersion = `openrouter:${data.model ?? model}`;
  return result;
}

/** For the health check: one tiny request, so a bad key or unavailable model shows up. */
export async function checkOpenRouter(): Promise<string> {
  if (!openRouterEnabled()) return "off";
  const started = Date.now();
  try {
    const r = await callOpenRouter({ contents: [{ role: "user", parts: [{ text: "Reply with the word ok." }] }], config: { maxOutputTokens: 1024 } }, "low");
    return `ok (${r.modelVersion}, ${Date.now() - started} ms)`;
  } catch (error) {
    return `failed: ${error instanceof Error ? error.message.slice(0, 120) : "unknown"}`;
  }
}
