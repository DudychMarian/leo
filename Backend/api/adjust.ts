import { handleAdjust, handleAnalyze } from "../src/handler.js";

// Vercel Function: POST /api/adjust, and POST /api/analyze through the rewrite in vercel.json
// (the Hobby plan allows 12 functions per deployment).
export async function POST(request: Request): Promise<Response> {
  const url = new URL(request.url);
  if (url.searchParams.get("op") === "analyze" || url.pathname.endsWith("/analyze")) return handleAnalyze(request);
  return handleAdjust(request);
}
