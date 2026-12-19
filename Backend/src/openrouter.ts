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
export async function callOpenRouter(request: Request, _effort: "low" | "normal"): Promise<GenerateContentResponse> {
  const contents: Content[] =
    typeof request.contents === "string" ? [{ role: "user", parts: [{ text: request.contents }] }]
    : Array.isArray(request.contents) ? (request.contents as Content[])
    : [];
  const parts = contents.flatMap((c) => c.parts ?? []);
  const hasImage = parts.some((p) => p.inlineData?.data);
  const model = hasImage ? OPENROUTER_VISION_MODEL : OPENROUTER_TEXT_MODEL;
  // Nemotron thinks at length by default and can spend the whole allowance before answering:
  // "/no_think" is NVIDIA's switch for that, and reasoning.enabled=false is OpenRouter's.
  const given = typeof request.config?.systemInstruction === "string" ? request.config.systemInstruction : "";
  const system = `/no_think\n${given}`.trim();

  const body: Record<string, unknown> = {
    model,
    messages: [{ role: "system", content: system }, { role: "user", content: toContent(parts) }],
    temperature: request.config?.temperature ?? 0.2,
    // At least 4096, so a little thinking can't leave no room for the answer.
    max_tokens: Math.min(Math.max(request.config?.maxOutputTokens ?? 8192, 4096), 8192),
    // No thinking: these answers need to be quick, and the prompt already lays out the steps.
    reasoning: { enabled: false, exclude: true },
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
      choices?: {
        finish_reason?: string;
        native_finish_reason?: string;
        error?: { message?: string; code?: number };
        message?: { content?: string | { text?: string }[] | null; reasoning?: string | null };
      }[];
    };
    const status = data.error?.code ?? (response.ok ? 200 : response.status);
    if (!response.ok || data.error) throw new OpenRouterError(data.error?.message ?? `HTTP ${response.status}`, status);
    return data;
  };

  // The plainest form of the same request: instructions inside the user message, no reasoning
  // setting. Used when an endpoint rejects the full request or answers it with nothing.
  const { reasoning: _, ...withoutReasoning } = body;
  const plain = {
    ...withoutReasoning,
    messages: [{ role: "user", content: [{ type: "text", text: system }, ...toContent(parts)] }],
  };

  const answerOf = (data: Awaited<ReturnType<typeof send>>) => {
    const content = data.choices?.[0]?.message?.content;
    const text = typeof content === "string" ? content : Array.isArray(content) ? content.map((c) => c.text ?? "").join("") : "";
    return text.trim();
  };
  /** What an empty answer looked like, without any of its text, to find out why. */
  const shapeOf = (data: Awaited<ReturnType<typeof send>>) => {
    const c = data.choices?.[0];
    if (!c) return `no choices; keys ${Object.keys(data).join(",") || "none"}`;
    return `finish ${c.finish_reason ?? "?"}/${c.native_finish_reason ?? "?"}, message keys ${Object.keys(c.message ?? {}).join(",") || "none"}, reasoning ${c.message?.reasoning?.length ?? 0} chars${c.error ? `, error ${c.error.code} ${c.error.message?.slice(0, 80)}` : ""}`;
  };

  let data;
  try {
    data = await send(body);
  } catch (error) {
    if (!(error instanceof OpenRouterError) || error.status !== 400) throw error;
    data = await send(plain);
  }
  let text = answerOf(data);
  if (!text) {
    console.warn(`OpenRouter empty answer from ${data.model ?? model} (${shapeOf(data)}); trying the plain request`);
    data = await send(plain);
    text = answerOf(data);
    if (!text) throw new OpenRouterError(`Empty answer twice (${shapeOf(data)}, model: ${data.model ?? model})`, 502);
  }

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
    // Shaped like a real tidy request (instructions, JSON answer), so a pass here means real use works.
    const r = await callOpenRouter({
      contents: [{ role: "user", parts: [{ text: "1. 2 boiled egs and toast\n2. flat white" }] }],
      config: {
        systemInstruction: "You tidy food journal lines. Fix spelling and drop filler. Answer with only a JSON array of strings, one per line, in the same order.",
        temperature: 0,
        maxOutputTokens: 1024,
      },
    }, "low");
    const answer = (r.text ?? "").trim();
    let lines = 0;
    try {
      const parsed = JSON.parse(answer.slice(answer.indexOf("["), answer.lastIndexOf("]") + 1));
      lines = Array.isArray(parsed) ? parsed.length : 0;
    } catch {}
    return `${lines === 2 ? "ok" : `unexpected answer (${answer.length} chars)`} (${r.modelVersion}, ${Date.now() - started} ms)`;
  } catch (error) {
    return `failed: ${error instanceof Error ? error.message.slice(0, 120) : "unknown"}`;
  }
}
