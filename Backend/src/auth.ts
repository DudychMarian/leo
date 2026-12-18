import { createHash, timingSafeEqual } from "node:crypto";
import { createRemoteJWKSet, jwtVerify, SignJWT } from "jose";
import { z } from "zod";
import { db } from "./db.js";
import { HttpError, json, readJSON } from "./http.js";

const appleKeys = createRemoteJWKSet(new URL("https://appleid.apple.com/auth/keys"));

/** The app's bundle id: Apple puts it in the token's audience. */
const bundleID = () => process.env.APPLE_BUNDLE_ID ?? "com.example.leo";

function sessionSecret(): Uint8Array {
  const secret = process.env.LEO_JWT_SECRET;
  if (!secret || secret.length < 32) throw new HttpError(500, "The server has no session secret configured (LEO_JWT_SECRET).");
  return new TextEncoder().encode(secret);
}

const SESSION_DAYS = 180;

async function issueSession(userID: string): Promise<string> {
  return new SignJWT({})
    .setProtectedHeader({ alg: "HS256" })
    .setSubject(userID)
    .setIssuer("leo")
    .setIssuedAt()
    .setExpirationTime(`${SESSION_DAYS}d`)
    .sign(sessionSecret());
}

/** The signed-in user's id, from `Authorization: Bearer <session>`. Throws 401 otherwise. */
export async function requireUser(request: Request): Promise<string> {
  const header = request.headers.get("authorization") ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : "";
  if (!token) throw new HttpError(401, "Please sign in.");
  let userID: string | undefined;
  try {
    const { payload } = await jwtVerify(token, sessionSecret(), { issuer: "leo", algorithms: ["HS256"] });
    userID = payload.sub;
  } catch {
    throw new HttpError(401, "Your session has expired. Please sign in again.");
  }
  // A deleted account's old session must stop working.
  const pool = await db();
  const { rowCount } = await pool.query("select 1 from users where id = $1", [userID]);
  if (!rowCount) throw new HttpError(401, "This account no longer exists. Please sign in again.");
  return userID!;
}

/**
 * A signed-in user, or (local development only) a caller with LEO_APP_TOKEN.
 * Returns the user id, or undefined for the dev token.
 */
export async function requireCaller(request: Request): Promise<string | undefined> {
  if (request.headers.get("authorization")) return requireUser(request);
  const devToken = process.env.LEO_APP_TOKEN;
  if (devToken && request.headers.get("x-leo-token") === devToken) return undefined;
  throw new HttpError(401, "Please sign in.");
}

const AppleSignIn = z.object({
  identityToken: z.string().min(20).max(10_000),
  /** The random value the app generated; Apple's token carries its SHA-256. */
  nonce: z.string().min(16).max(200),
  /** Apple only shares these the first time someone signs in. */
  email: z.string().email().max(320).optional(),
});

/** POST /api/auth/apple: checks Apple's token, finds or creates the user, returns a Leo session. */
export async function signInWithApple(request: Request): Promise<Response> {
  const body = AppleSignIn.safeParse(await readJSON(request));
  if (!body.success) throw new HttpError(400, "Invalid sign-in request.");

  let sub: string;
  let email: string | undefined;
  try {
    const { payload } = await jwtVerify(body.data.identityToken, appleKeys, {
      issuer: "https://appleid.apple.com",
      audience: bundleID(),
    });
    const expectedNonce = createHash("sha256").update(body.data.nonce).digest("hex");
    if (payload.nonce !== expectedNonce) throw new Error("nonce mismatch");
    if (!payload.sub) throw new Error("no subject");
    sub = payload.sub;
    email = typeof payload.email === "string" ? payload.email : body.data.email;
  } catch {
    throw new HttpError(401, "Apple couldn't confirm this sign-in. Please try again.");
  }
  return json(200, await openSession(sub, email));
}

const InviteSignIn = z.object({
  code: z.string().min(8).max(100),
  /** A random key the app makes once and keeps in the Keychain; it is the account. */
  accountKey: z.string().min(32).max(200),
});

const sha256 = (text: string) => createHash("sha256").update(text).digest();
const normalizeCode = (code: string) => code.toUpperCase().replace(/[^A-Z0-9]/g, "");

/**
 * POST /api/auth/invite: sign-in for installs that can't use Sign in with Apple (a free Apple
 * developer account). Needs LEO_INVITE_CODE on the server; without it the route doesn't exist.
 */
export async function signInWithInvite(request: Request): Promise<Response> {
  const expected = process.env.LEO_INVITE_CODE;
  if (!expected) throw new HttpError(404, "Not found.");
  const body = InviteSignIn.safeParse(await readJSON(request));
  if (!body.success) throw new HttpError(400, "Invalid sign-in request.");
  if (!timingSafeEqual(sha256(normalizeCode(body.data.code)), sha256(normalizeCode(expected)))) {
    throw new HttpError(401, "That invite code isn't right.");
  }
  const sub = "key:" + sha256(body.data.accountKey).toString("hex");
  return json(200, await openSession(sub, undefined));
}

/**
 * POST /api/auth/dev: a test account for the Simulator and local development.
 * Only works when LEO_DEV_AUTH=1, and never on a Vercel production deployment.
 */
export async function signInForDevelopment(): Promise<Response> {
  if (process.env.LEO_DEV_AUTH !== "1" || process.env.VERCEL_ENV === "production") {
    throw new HttpError(404, "Not found.");
  }
  return json(200, await openSession("dev-user", "dev@example.com"));
}

async function openSession(appleSub: string, email: string | undefined) {
  const pool = await db();
  const { rows } = await pool.query<{ id: string; email: string | null; created_at: Date; is_new: boolean }>(
    `insert into users (apple_sub, email) values ($1, $2)
     on conflict (apple_sub) do update set email = coalesce(users.email, excluded.email)
     returning id, email, created_at, (xmax = 0) as is_new`,
    [appleSub, email ?? null],
  );
  const user = rows[0]!;
  return {
    token: await issueSession(user.id),
    user: { id: user.id, email: user.email, createdAt: user.created_at, isNew: user.is_new },
  };
}

/** GET /api/account */
export async function getAccount(request: Request): Promise<Response> {
  const userID = await requireUser(request);
  const pool = await db();
  const { rows } = await pool.query("select id, email, created_at from users where id = $1", [userID]);
  const user = rows[0];
  return json(200, { id: user.id, email: user.email, createdAt: user.created_at });
}

/** DELETE /api/account: removes the user and, through the foreign keys, every row they own. */
export async function deleteAccount(request: Request): Promise<Response> {
  const userID = await requireUser(request);
  const pool = await db();
  await pool.query("delete from users where id = $1", [userID]);
  return json(200, { deleted: true });
}
