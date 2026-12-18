# Leo backend

Node/TypeScript on Vercel, with Postgres (Neon now; any Postgres later, such as your own VPS).

| Route | What it does |
|---|---|
| `POST /api/auth/apple` | Sign in with Apple: checks Apple's identity token, creates the user, returns a Leo session token |
| `POST /api/auth/dev` | Test account for local development only (needs `LEO_DEV_AUTH=1`, never on in production) |
| `GET` / `DELETE /api/account` | The signed-in account; DELETE removes the user and all their data |
| `POST /api/sync` | Sends the phone's changes and returns everything newer than the phone's last change number |
| `PUT` / `GET /api/photos/:entryId` | Meal photos (JPEG, up to 3 MB) |
| `GET /api/health` | Public. Whether the database works and which services are set up (`?deep=1` also calls them; kept 10 min) |
| `GET /api/foods/search?q=` | Food search across Open Food Facts, USDA and FatSecret |
| `GET /api/foods/barcode/:code` | Barcode lookup (Open Food Facts, then USDA, then FatSecret) |
| `POST /api/estimate` | AI calorie estimate with Gemma 4 on the Gemini API (`gemma-4-31b-it`, with Google Search), streamed as JSON lines |

Text-only estimates, food searches and barcodes are cached in Postgres (`cache` table) and shared
between users: the same line ("flat white") is answered from the cache for 30 days without calling
the AI or counting against the daily limit. Photos and edits are always estimated fresh. For text
estimates, close database matches are handed to the AI so it rarely needs to search the web.

Every route except sign-in needs `Authorization: Bearer <session token>`. Each user gets
`LEO_DAILY_ESTIMATES` estimates a day (default 150). The tables are created on first use (`src/db.ts`).

## Environment variables

| Name | Value |
|---|---|
| `DATABASE_URL` | Postgres connection string, e.g. Neon's pooled URL (`...-pooler...neon.tech/...?sslmode=require`) |
| `LEO_JWT_SECRET` | A long random string, at least 32 characters (`openssl rand -hex 32`). Changing it signs everyone out |
| `GEMINI_API_KEY` | From Google AI Studio |
| `LEO_ESTIMATE_MODEL` | Optional, default `gemini-3.6-flash`. `LEO_FALLBACK_MODEL` (default `gemma-4-26b-a4b-it`) is used when it's busy or out of quota |
| `TAVILY_API_KEY` | Optional web search for estimates (tavily.com, 1,000 free a month). Without it, estimates use the food databases and the model's own knowledge |
| `LEO_GOOGLE_SEARCH` | `1` to let Gemini use Google Search. Not free on current models |
| `APPLE_BUNDLE_ID` | The app's bundle id (default `com.example.leo`) |
| `USDA_API_KEY` | Free key from fdc.nal.usda.gov/api-key-signup (1,000/hour). Without one, `DEMO_KEY` allows 50 a day |
| `FATSECRET_CLIENT_ID`, `FATSECRET_CLIENT_SECRET` | Optional. Free plan: US foods only, no barcodes, and FatSecret only answers from IP addresses you register (works from a VPS, not from Vercel) |
| `FATSECRET_SCOPE` | Optional, e.g. `basic barcode` once you have FatSecret Premier Free |
| `LEO_FALLBACK_MODEL` | Used once when the main model is overloaded. Default `gemma-4-26b-a4b-it` |
| `LEO_DAILY_ESTIMATES` | Optional, estimates per user per day |
| `LEO_APP_TOKEN`, `LEO_DEV_AUTH`, `LEO_MOCK` | Local development only. Leave unset on Vercel |

## Run locally

```bash
npm install
npm run db:local          # a local Postgres (PGlite) on port 5544, data in .localdb/
```

In a second terminal:

```bash
DATABASE_URL=postgres://postgres:postgres@127.0.0.1:5544/postgres \
LEO_JWT_SECRET=local-dev-secret-at-least-32-characters \
LEO_DEV_AUTH=1 LEO_MOCK=1 LEO_APP_TOKEN=dev-token npm run dev
```

`LEO_MOCK=1` gives canned estimates without an API key. Debug builds in the Simulator call
`http://127.0.0.1:8787/api` and show a "Use test account" button on the sign-in screen.

## Deploy (Neon + Vercel)

1. Create a Neon project and copy its pooled connection string.
2. Import `Backend/` as a Vercel project and set `DATABASE_URL`, `LEO_JWT_SECRET`,
   `GEMINI_API_KEY` and `APPLE_BUNDLE_ID`.
3. Deploy, then put the URL in `Leo/App/AppConfig.swift` (`apiBaseURL`, the non-Simulator branch).

## Moving to your own Postgres later

The code only uses plain Postgres. Dump from Neon and restore on the VPS, then change `DATABASE_URL`:

```bash
pg_dump --no-owner --no-acl "$NEON_URL" > leo.sql
psql "$VPS_URL" < leo.sql
```
