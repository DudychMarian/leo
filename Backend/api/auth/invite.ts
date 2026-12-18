import { signInWithInvite } from "../../src/auth.js";
import { route } from "../../src/http.js";

// POST /api/auth/invite
export const POST = (request: Request) => route(() => signInWithInvite(request));
