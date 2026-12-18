import { route } from "../src/http.js";
import { sync } from "../src/sync.js";

// POST /api/sync
export const POST = (request: Request) => route(() => sync(request));
