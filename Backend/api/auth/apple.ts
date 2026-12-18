import { signInWithApple } from "../../src/auth.js";
import { route } from "../../src/http.js";

// POST /api/auth/apple
export const POST = (request: Request) => route(() => signInWithApple(request));
