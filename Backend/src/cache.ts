import { db } from "./db.js";

/*
 * Two layers: a small in-memory map per server instance, then the shared Postgres table.
 * Misses (null) are cached for a shorter time, so a product added to a database later is found.
 */

type Entry = { value: unknown; expires: number };
const memory = new Map<string, Entry>();
const MEMORY_LIMIT = 500;

export async function cached<T>(
  key: string,
  ttlSeconds: number,
  missTtlSeconds: number,
  load: () => Promise<T>,
): Promise<T> {
  const hit = await readCache<T>(key);
  if (hit !== undefined) return hit;
  const value = await load();
  const empty = value === null || (Array.isArray(value) && value.length === 0);
  await writeCache(key, value, empty ? missTtlSeconds : ttlSeconds);
  return value;
}

export async function readCache<T>(key: string): Promise<T | undefined> {
  const local = memory.get(key);
  if (local && local.expires > Date.now()) return local.value as T;
  try {
    const pool = await db();
    const { rows } = await pool.query<{ value: T; expires_at: Date }>(
      `update cache set hits = hits + 1 where key = $1 and expires_at > now() returning value, expires_at`,
      [key],
    );
    if (!rows[0]) return undefined;
    remember(key, rows[0].value, rows[0].expires_at.getTime());
    return rows[0].value;
  } catch (error) {
    // The cache must never break a lookup.
    console.warn("cache read:", String(error).slice(0, 200));
    return undefined;
  }
}

export async function writeCache(key: string, value: unknown, ttlSeconds: number): Promise<void> {
  const expires = Date.now() + ttlSeconds * 1000;
  remember(key, value, expires);
  try {
    const pool = await db();
    await pool.query(
      `insert into cache (key, value, expires_at) values ($1, $2, $3)
       on conflict (key) do update set value = excluded.value, expires_at = excluded.expires_at, created_at = now()`,
      [key, JSON.stringify(value), new Date(expires)],
    );
    // Now and then, clear out expired rows.
    if (Math.random() < 0.01) await pool.query("delete from cache where expires_at < now()");
  } catch (error) {
    console.warn("cache write:", String(error).slice(0, 200));
  }
}

function remember(key: string, value: unknown, expires: number) {
  if (memory.size >= MEMORY_LIMIT) memory.delete(memory.keys().next().value!);
  memory.set(key, { value, expires });
}
