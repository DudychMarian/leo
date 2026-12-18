import { signInForDevelopment } from "../../src/auth.js";
import { route } from "../../src/http.js";

// POST /api/auth/dev: only answers when LEO_DEV_AUTH=1 outside production.
export const POST = () => route(() => signInForDevelopment());
