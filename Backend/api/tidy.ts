import { handleTidy } from "../src/handler.js";

// Vercel Function: POST /api/tidy
export async function POST(request: Request): Promise<Response> {
  return handleTidy(request);
}
