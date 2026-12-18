import { deleteAccount, getAccount } from "../src/auth.js";
import { route } from "../src/http.js";

// GET and DELETE /api/account
export const GET = (request: Request) => route(() => getAccount(request));
export const DELETE = (request: Request) => route(() => deleteAccount(request));
