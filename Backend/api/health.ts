import { health } from "../src/health.js";
import { route } from "../src/http.js";

// GET /api/health
export const GET = (request: Request) => route(() => health(request));
