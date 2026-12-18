import { z } from "zod";
import { requireUser } from "./auth.js";
import { db } from "./db.js";
import { HttpError, json, readJSON } from "./http.js";

/*
 * Sync in one round trip: the app sends what changed on the phone and the last change number it
 * has seen; the server saves those, then answers with everything newer than that number.
 * Deleted rows stay as empty "deleted" markers so other devices learn about the deletion.
 * The latest write wins.
 */

const isoDate = z.string().datetime({ offset: true });
const number = z.number().finite();

const Entry = z.object({
  id: z.string().uuid(),
  eatenAt: isoDate,
  kind: z.string().max(40).default(""),
  note: z.string().max(4000).default(""),
  title: z.string().max(300).default(""),
  tidy: z.string().max(4000).default(""),
  calories: number.default(0),
  protein: number.default(0),
  carbs: number.default(0),
  fat: number.default(0),
  items: z.array(z.record(z.string(), z.unknown())).max(60).default([]),
  description: z.string().max(4000).default(""),
  reasoning: z.string().max(8000).default(""),
  confidence: z.number().int().min(0).max(100).default(0),
  sources: z.array(z.record(z.string(), z.unknown())).max(30).default([]),
  hasPhoto: z.boolean().default(false),
  deleted: z.boolean().default(false),
});

const WeighIn = z.object({
  id: z.string().uuid(),
  measuredAt: isoDate,
  kilograms: number.min(0).max(1000),
  note: z.string().max(1000).default(""),
  source: z.string().max(20).default(""),
  healthID: z.string().max(100).default(""),
  deleted: z.boolean().default(false),
});

const SavedMeal = z.object({
  id: z.string().uuid(),
  name: z.string().max(300).default(""),
  kind: z.string().max(40).default(""),
  items: z.array(z.record(z.string(), z.unknown())).max(60).default([]),
  lastUsed: isoDate,
  useCount: z.number().int().min(0).default(0),
  deleted: z.boolean().default(false),
});

const SyncRequest = z.object({
  since: z.number().int().min(0).default(0),
  entries: z.array(Entry).max(2000).default([]),
  weighIns: z.array(WeighIn).max(2000).default([]),
  savedMeals: z.array(SavedMeal).max(500).default([]),
  /** Goals, health profile and preferences: simple key → value pairs. */
  settings: z.record(z.string().max(80), z.union([z.string().max(500), number, z.boolean()])).optional(),
});

const PULL_LIMIT = 5000;

/** POST /api/sync */
export async function sync(request: Request): Promise<Response> {
  const userID = await requireUser(request);
  const parsed = SyncRequest.safeParse(await readJSON(request));
  if (!parsed.success) throw new HttpError(400, parsed.error.issues[0]?.message ?? "Invalid sync request.");
  const body = parsed.data;

  const pool = await db();
  const client = await pool.connect();
  try {
    await client.query("begin");

    for (const e of body.entries) {
      const gone = e.deleted;
      // "where entries.user_id = …" stops anyone overwriting a row that belongs to someone else.
      await client.query(
        `insert into entries (id, user_id, eaten_at, kind, note, title, calories, protein, carbs, fat,
                              items, description, reasoning, confidence, sources, has_photo, deleted, tidy)
         values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18)
         on conflict (id) do update set
           eaten_at = excluded.eaten_at, kind = excluded.kind, note = excluded.note, title = excluded.title,
           calories = excluded.calories, protein = excluded.protein, carbs = excluded.carbs, fat = excluded.fat,
           items = excluded.items, description = excluded.description, reasoning = excluded.reasoning,
           confidence = excluded.confidence, sources = excluded.sources, has_photo = excluded.has_photo,
           deleted = excluded.deleted, tidy = excluded.tidy, seq = nextval('change_seq'), updated_at = now()
         where entries.user_id = excluded.user_id`,
        [
          e.id, userID, e.eatenAt, e.kind,
          gone ? "" : e.note, gone ? "" : e.title,
          gone ? 0 : e.calories, gone ? 0 : e.protein, gone ? 0 : e.carbs, gone ? 0 : e.fat,
          JSON.stringify(gone ? [] : e.items), gone ? "" : e.description, gone ? "" : e.reasoning,
          gone ? 0 : e.confidence, JSON.stringify(gone ? [] : e.sources), gone ? false : e.hasPhoto, gone, gone ? "" : e.tidy,
        ],
      );
      if (gone || !e.hasPhoto) await client.query("delete from photos where entry_id = $1 and user_id = $2", [e.id, userID]);
    }

    for (const w of body.weighIns) {
      await client.query(
        `insert into weigh_ins (id, user_id, measured_at, kilograms, note, source, health_id, deleted) values ($1,$2,$3,$4,$5,$6,$7,$8)
         on conflict (id) do update set measured_at = excluded.measured_at, kilograms = excluded.kilograms,
           note = excluded.note, source = excluded.source, health_id = excluded.health_id,
           deleted = excluded.deleted, seq = nextval('change_seq'), updated_at = now()
         where weigh_ins.user_id = excluded.user_id`,
        [w.id, userID, w.measuredAt, w.deleted ? 0 : w.kilograms, w.deleted ? "" : w.note, w.source, w.healthID, w.deleted],
      );
    }

    for (const m of body.savedMeals) {
      await client.query(
        `insert into saved_meals (id, user_id, name, kind, items, last_used, use_count, deleted)
         values ($1,$2,$3,$4,$5,$6,$7,$8)
         on conflict (id) do update set name = excluded.name, kind = excluded.kind, items = excluded.items,
           last_used = excluded.last_used, use_count = excluded.use_count, deleted = excluded.deleted,
           seq = nextval('change_seq'), updated_at = now()
         where saved_meals.user_id = excluded.user_id`,
        [m.id, userID, m.deleted ? "" : m.name, m.kind, JSON.stringify(m.deleted ? [] : m.items), m.lastUsed, m.useCount, m.deleted],
      );
    }

    if (body.settings) {
      await client.query(
        `insert into profiles (user_id, settings) values ($1, $2)
         on conflict (user_id) do update set settings = excluded.settings, seq = nextval('change_seq'), updated_at = now()`,
        [userID, JSON.stringify(body.settings)],
      );
    }

    // Pull: everything newer than what the phone has.
    const entries = await client.query(
      `select * from entries where user_id = $1 and seq > $2 order by seq limit ${PULL_LIMIT}`,
      [userID, body.since],
    );
    const weighIns = await client.query(
      `select * from weigh_ins where user_id = $1 and seq > $2 order by seq limit ${PULL_LIMIT}`,
      [userID, body.since],
    );
    const savedMeals = await client.query(
      `select * from saved_meals where user_id = $1 and seq > $2 order by seq limit ${PULL_LIMIT}`,
      [userID, body.since],
    );
    const profile = await client.query(`select settings, seq from profiles where user_id = $1 and seq > $2`, [
      userID,
      body.since,
    ]);
    await client.query("commit");

    const seqs = [...entries.rows, ...weighIns.rows, ...savedMeals.rows, ...profile.rows].map((r) => Number(r.seq));
    const full = [entries, weighIns, savedMeals].some((r) => r.rowCount === PULL_LIMIT);
    return json(200, {
      cursor: Math.max(body.since, ...seqs),
      hasMore: full,
      entries: entries.rows.map((r) => ({
        id: r.id,
        eatenAt: r.eaten_at.toISOString(),
        kind: r.kind,
        note: r.note,
        title: r.title,
        tidy: r.tidy ?? "",
        calories: r.calories,
        protein: r.protein,
        carbs: r.carbs,
        fat: r.fat,
        items: r.items,
        description: r.description,
        reasoning: r.reasoning,
        confidence: r.confidence,
        sources: r.sources,
        hasPhoto: r.has_photo,
        deleted: r.deleted,
      })),
      weighIns: weighIns.rows.map((r) => ({
        id: r.id,
        measuredAt: r.measured_at.toISOString(),
        kilograms: r.kilograms,
        note: r.note ?? "",
        source: r.source ?? "",
        healthID: r.health_id ?? "",
        deleted: r.deleted,
      })),
      savedMeals: savedMeals.rows.map((r) => ({
        id: r.id,
        name: r.name,
        kind: r.kind,
        items: r.items,
        lastUsed: r.last_used.toISOString(),
        useCount: r.use_count,
        deleted: r.deleted,
      })),
      settings: profile.rows[0]?.settings,
    });
  } catch (error) {
    await client.query("rollback").catch(() => {});
    throw error;
  } finally {
    client.release();
  }
}

const MAX_PHOTO_BYTES = 3 * 1024 * 1024;

/** PUT /api/photos/:entryId with a JPEG body. The entry must already be synced. */
export async function putPhoto(request: Request, entryID: string): Promise<Response> {
  const userID = await requireUser(request);
  if (!z.string().uuid().safeParse(entryID).success) throw new HttpError(400, "Invalid photo id.");
  const bytes = Buffer.from(await request.arrayBuffer());
  if (bytes.length === 0 || bytes.length > MAX_PHOTO_BYTES) throw new HttpError(413, "The photo is too large.");
  if (bytes[0] !== 0xff || bytes[1] !== 0xd8) throw new HttpError(415, "Photos must be JPEG.");
  const pool = await db();
  const { rowCount } = await pool.query(
    `insert into photos (entry_id, user_id, jpeg)
     select id, user_id, $3 from entries where id = $1 and user_id = $2 and not deleted
     on conflict (entry_id) do update set jpeg = excluded.jpeg, updated_at = now()
     where photos.user_id = excluded.user_id`,
    [entryID, userID, bytes],
  );
  if (!rowCount) throw new HttpError(404, "Entry not found.");
  return json(200, { saved: true });
}

/** GET /api/photos/:entryId */
export async function getPhoto(request: Request, entryID: string): Promise<Response> {
  const userID = await requireUser(request);
  if (!z.string().uuid().safeParse(entryID).success) throw new HttpError(400, "Invalid photo id.");
  const pool = await db();
  const { rows } = await pool.query<{ jpeg: Buffer }>("select jpeg from photos where entry_id = $1 and user_id = $2", [
    entryID,
    userID,
  ]);
  if (!rows[0]) throw new HttpError(404, "Photo not found.");
  return new Response(new Uint8Array(rows[0].jpeg), {
    status: 200,
    headers: { "content-type": "image/jpeg", "cache-control": "private, max-age=86400" },
  });
}

/** Counts one AI estimate against the user's daily limit. Throws 429 once it's used up. */
export async function countEstimate(userID: string): Promise<void> {
  const limit = Number(process.env.LEO_DAILY_ESTIMATES ?? 150);
  const pool = await db();
  const { rows } = await pool.query<{ estimates: number }>(
    `insert into usage (user_id, day, estimates) values ($1, current_date, 1)
     on conflict (user_id, day) do update set estimates = usage.estimates + 1
     returning estimates`,
    [userID],
  );
  if ((rows[0]?.estimates ?? 0) > limit) {
    throw new HttpError(429, "You've reached today's limit for estimates. It resets tomorrow.");
  }
}
