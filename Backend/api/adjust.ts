import { handleAdjust, handleAnalyze, handleGroupFoods } from "../src/handler.js";

// Vercel Function: POST /api/adjust, plus /api/analyze and /api/group-foods through the rewrites in
// vercel.json (the Hobby plan allows 12 functions per deployment).
export async function POST(request: Request): Promise<Response> {
  const url = new URL(request.url);
  const op = url.searchParams.get("op");
  if (op === "analyze" || url.pathname.endsWith("/analyze")) return handleAnalyze(request);
  if (op === "group" || url.pathname.endsWith("/group-foods")) return handleGroupFoods(request);
  return handleAdjust(request);
}
