import { handleEstimate } from "../src/handler.js";

// Vercel Function: POST /api/estimate
export async function POST(request: Request): Promise<Response> {
  return handleEstimate(request);
}
