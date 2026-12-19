import { handleAdjust } from "../src/handler.js";

// Vercel Function: POST /api/adjust
export async function POST(request: Request): Promise<Response> {
  return handleAdjust(request);
}
