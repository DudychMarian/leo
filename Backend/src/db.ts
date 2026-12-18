import pg from "pg";
import { HttpError } from "./http.js";

/**
 * Plain Postgres through node-postgres, so the same code runs on Neon today and on your own
 * server later: only DATABASE_URL changes.
 */
let pool: pg.Pool | undefined;
let ready: Promise<void> | undefined;

export async function db(): Promise<pg.Pool> {
  const url = process.env.DATABASE_URL;
  if (!url) throw new HttpError(500, "The server has no database configured (DATABASE_URL).");
  pool ??= new pg.Pool({
    connectionString: url,
    max: 3,
    idleTimeoutMillis: 10_000,
    // Neon's strings end in channel_binding=require; node-postgres needs it switched on in code.
    enableChannelBinding: url.includes("channel_binding=require"),
  });
  // Create tables on first use, so a fresh database needs no manual setup.
  ready ??= migrate(pool).catch((error) => {
    ready = undefined;
    throw error;
  });
  await ready;
  return pool;
}

/** Idempotent: safe to run on every cold start. */
export async function migrate(client: pg.Pool | pg.Client): Promise<void> {
  await client.query(SCHEMA);
}

const SCHEMA = `
-- Every insert or update takes the next number, so a device can ask for "everything after N".
create sequence if not exists change_seq;

create table if not exists users (
  id uuid primary key default gen_random_uuid(),
  apple_sub text not null unique,
  email text,
  created_at timestamptz not null default now()
);

create table if not exists profiles (
  user_id uuid primary key references users(id) on delete cascade,
  settings jsonb not null default '{}'::jsonb,
  seq bigint not null default nextval('change_seq'),
  updated_at timestamptz not null default now()
);

create table if not exists entries (
  id uuid primary key,
  user_id uuid not null references users(id) on delete cascade,
  eaten_at timestamptz not null,
  kind text not null default '',
  note text not null default '',
  title text not null default '',
  calories double precision not null default 0,
  protein double precision not null default 0,
  carbs double precision not null default 0,
  fat double precision not null default 0,
  items jsonb not null default '[]'::jsonb,
  description text not null default '',
  reasoning text not null default '',
  confidence integer not null default 0,
  sources jsonb not null default '[]'::jsonb,
  has_photo boolean not null default false,
  deleted boolean not null default false,
  seq bigint not null default nextval('change_seq'),
  updated_at timestamptz not null default now()
);
create index if not exists entries_user_seq on entries (user_id, seq);
create index if not exists entries_user_day on entries (user_id, eaten_at) where not deleted;

create table if not exists weigh_ins (
  id uuid primary key,
  user_id uuid not null references users(id) on delete cascade,
  measured_at timestamptz not null,
  kilograms double precision not null,
  deleted boolean not null default false,
  seq bigint not null default nextval('change_seq'),
  updated_at timestamptz not null default now()
);
create index if not exists weigh_ins_user_seq on weigh_ins (user_id, seq);
alter table entries add column if not exists tidy text not null default '';
alter table weigh_ins add column if not exists note text not null default '';
alter table weigh_ins add column if not exists source text not null default '';
alter table weigh_ins add column if not exists health_id text not null default '';

create table if not exists saved_meals (
  id uuid primary key,
  user_id uuid not null references users(id) on delete cascade,
  name text not null default '',
  kind text not null default '',
  items jsonb not null default '[]'::jsonb,
  last_used timestamptz not null default now(),
  use_count integer not null default 0,
  deleted boolean not null default false,
  seq bigint not null default nextval('change_seq'),
  updated_at timestamptz not null default now()
);
create index if not exists saved_meals_user_seq on saved_meals (user_id, seq);

create table if not exists photos (
  entry_id uuid primary key references entries(id) on delete cascade,
  user_id uuid not null references users(id) on delete cascade,
  jpeg bytea not null,
  updated_at timestamptz not null default now()
);

-- Shared lookups (food searches, barcodes, AI estimates), so the same question is answered once.
create table if not exists cache (
  key text primary key,
  value jsonb not null,
  hits integer not null default 0,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
create index if not exists cache_expires on cache (expires_at);

-- AI estimates per user per day, for the daily limit.
create table if not exists usage (
  user_id uuid not null references users(id) on delete cascade,
  day date not null,
  estimates integer not null default 0,
  primary key (user_id, day)
);
`;
