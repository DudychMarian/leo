<div align="center">

<img src="Leo/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="120" alt="Leo app icon" />

# Leo

**A food journal for iPhone that's as quick as writing a note.**

Type, say or photograph what you ate. Leo works out the calories and macros, keeps your day on one page and tracks your goals.

![iOS 18+](https://img.shields.io/badge/iOS-18%2B-2F01FF?logo=apple&logoColor=white)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI + SwiftData](https://img.shields.io/badge/SwiftUI-SwiftData-0A84FF)
![Node 20+](https://img.shields.io/badge/Node-20%2B-339933?logo=node.js&logoColor=white)
![Vercel + Postgres](https://img.shields.io/badge/Vercel-Postgres-000000?logo=vercel&logoColor=white)

</div>

<p align="center">
  <img src="docs/screenshots/journal.png" width="19%" alt="Journal" />
  <img src="docs/screenshots/edit-entry.png" width="19%" alt="Edit entry" />
  <img src="docs/screenshots/goals.png" width="19%" alt="Daily goals" />
  <img src="docs/screenshots/calendar.png" width="19%" alt="Calendar with logged days" />
  <img src="docs/screenshots/journal-dark.png" width="19%" alt="Dark mode" />
</p>
<p align="center"><sub>Journal · Edit entry · Daily goals · Calendar · Dark mode</sub></p>

---

## Contents

- [What Leo does](#what-leo-does)
- [How it works](#how-it-works)
- [Run it locally](#run-it-locally)
- [Working on the code](#working-on-the-code)
- [Deploying the backend](#deploying-the-backend)
- [Project layout](#project-layout)
- [Privacy](#privacy)
- [Troubleshooting](#troubleshooting)

## What Leo does

| | |
|---|---|
| ✍️ **Log like a note** | Each line on the day page is a meal. Type *"flat white"* or *"chicken, rice and roasted veg"* and Leo fills in the calories. |
| 🎙️ **Voice and photos** | Dictate a meal, or take or pick a photo and let the AI read the plate. |
| 🔎 **Real food data** | Food search and barcode scanning use Open Food Facts, USDA FoodData Central and FatSecret. |
| 🧩 **Build a Meal** | Put a meal together from ingredients. Swipe left to remove one; tap one to change its portion. |
| ✨ **Change with AI** | Open an entry and say what was different (*"3 eggs, no salad"*). Leo changes only those foods. |
| 🎯 **Goals** | A calorie target with carbs, protein and fat rings. You can base the plan on your health profile. |
| ⚖️ **Weight and progress** | A weight chart from Apple Health, plus progress photos kept on the phone. |
| 📅 **Streaks and calendar** | A paw streak counter, and a month calendar that marks the days you logged. |
| 📱 **Widgets** | Calories left and today's carbs, protein and fat on the Home Screen (small and medium) and the Lock Screen. They update as you log and reset at midnight. |
| 🔔 **Reminders** | Optional daily reminders for breakfast, lunch and dinner. |
| ☁️ **Sync and export** | Sign in with Apple to sync between devices. You can export everything to CSV or delete your account. |
| 🌙 **Dark mode** | Every screen, plus light, dark and tinted app icons. |

## How it works

```mermaid
flowchart LR
    subgraph iPhone
        A[SwiftUI views] --> B[(SwiftData<br/>on device)]
        A --> C[LeoAPI client]
    end
    C -- HTTPS + session token --> D[Vercel functions<br/>Backend/api]
    D --> E[(Postgres<br/>Neon)]
    D --> F[OpenRouter: NVIDIA Nemotron<br/>then Gemini as backup<br/>AI estimates]
    D --> G[Open Food Facts<br/>USDA · FatSecret]
```

- **The app works offline first.** Meals are saved in SwiftData on the phone straight away and synced later in the background (`SyncEngine`).
- **The backend** is a small set of Node/TypeScript functions on Vercel. It handles sign-in, sync, meal photos, food search, barcodes and AI estimates.
- **Estimates stream back** as JSON lines, so the app can show progress such as "Searching…" or "Estimating…" while it waits.
- **Repeated questions are cached** in Postgres for 30 days and shared between users. *"Flat white"* is answered from the cache, which saves time and AI quota.

## Run it locally

### 1. What you need

| Tool | Version |
|---|---|
| macOS with **Xcode** | Xcode 26 or later, with an iOS 18+ Simulator |
| **Node.js** | 20 or later (`node -v`) |
| An Apple ID | Only for running on a real iPhone (a free Personal Team is enough) |

You **don't** need any API keys for local development: the backend has a mock mode.

### 2. Get the code

```bash
git clone https://github.com/DudychMarian/leo.git
cd leo
```

### 3. Start the backend (mock mode)

The first terminal runs a local Postgres. It's [PGlite](https://pglite.dev), so nothing needs installing:

```bash
cd Backend
npm install
npm run db:local
```

The second terminal runs the API on `http://127.0.0.1:8787`:

```bash
cd Backend
DATABASE_URL=postgres://postgres:postgres@127.0.0.1:5544/postgres \
LEO_JWT_SECRET=local-dev-secret-at-least-32-characters \
LEO_DEV_AUTH=1 LEO_MOCK=1 LEO_APP_TOKEN=dev-token npm run dev
```

| Flag | What it does |
|---|---|
| `LEO_MOCK=1` | Returns made-up estimates, so you need no Gemini key |
| `LEO_DEV_AUTH=1` | Turns on the **Use test account** button on the sign-in screen |
| `LEO_APP_TOKEN=dev-token` | Lets Debug builds call the API without signing in |

Check that it's up: `curl http://127.0.0.1:8787/api/health`

### 4. Run the app

1. Open `Leo.xcodeproj` in Xcode.
2. Choose the **Leo** scheme and an **iPhone Simulator**.
3. Press **⌘R**.
4. On the sign-in screen, tap **Use test account**.

Debug builds in the Simulator always talk to `http://127.0.0.1:8787/api`. Builds for a real phone use the live server set in `Leo/App/AppConfig.swift`.

### 5. Start with sample data (optional)

In Xcode, go to **Product → Scheme → Edit Scheme… → Run → Arguments** and add:

```
-seedSampleData
-inMemoryStore
```

This fills about ten days of meals and keeps them in memory, so your own data is never touched. The screenshots above were taken this way.

### 6. Run on your iPhone (optional)

1. Connect the iPhone and turn on **Developer Mode** (Settings → Privacy & Security).
2. In Xcode → **Settings → Accounts**, add your Apple ID.
3. In the **Leo** target → **Signing & Capabilities**, choose your team and, if you need to, change the bundle identifier to one of your own.
4. Pick the phone at the top of the window and press **⌘R**.

> [!NOTE]
> With a free Personal Team, the app stops opening after **7 days**. Press **Run** again in Xcode to renew it. Settings in the app shows when the current build expires.

## Working on the code

### Useful launch arguments (Debug only)

| Argument | Effect |
|---|---|
| `-seedSampleData` | Adds sample meals, goals and weights |
| `-inMemoryStore` | Uses a throwaway database |
| `-skipSignIn` | Goes straight to the journal |
| `-previewEditEntry` | Opens the newest meal in the editor on launch |
| `-fakeCamera`, `-fakeDictation` | Simulator stand-ins for the camera and the microphone |
| `-previewWidgets` | Shows the widget designs at their real sizes with today's numbers |
| `-slowRefresh` | Slows pull-to-refresh down so you can see the animation |

### Building from the command line

```bash
xcodebuild -project Leo.xcodeproj -scheme Leo \
  -destination 'platform=iOS Simulator,name=iPhone 17' build
```

```bash
cd Backend && npm run typecheck
```

### Conventions

- **New Swift files are picked up automatically.** The project uses folder-synced groups, so you don't need to touch the `.xcodeproj`.
- **Shared styles** live in `Views/Components`: use `Color.leoCard`, `PageBackground()`, `.leoGlass(in:)`, the macro colours `.macroCarbs` / `.macroProtein` / `.macroFat`, and `.buttonStyle(.haptic(.plain))` for tappable things.
- **Data model changes:** SwiftData migrates added or removed properties automatically. Give every new property a default value, which sync and CloudKit need.
- **API changes:** routes live in `Backend/api/` (one file per route) and call shared code in `Backend/src/`. Tables are created on first use in `src/db.ts`.

## Deploying the backend

1. Create a free [Neon](https://neon.tech) Postgres project and copy its **pooled** connection string.
2. Import `Backend/` into [Vercel](https://vercel.com) as a project.
3. Add the environment variables. `Backend/scripts/set-secrets.sh` asks for each one, so keys never end up in your shell history:

   | Name | Value |
   |---|---|
   | `DATABASE_URL` | The Neon pooled connection string |
   | `LEO_JWT_SECRET` | `openssl rand -hex 32` |
   | `GEMINI_API_KEY` | From [Google AI Studio](https://aistudio.google.com) |
   | `OPENROUTER_API_KEY` | Optional. From [OpenRouter](https://openrouter.ai/settings/keys). Estimates then use NVIDIA's free Nemotron models first (Lightning for text, Super VL for photos) and fall back to Gemini. Free limit: 50 requests a day, or 1,000 once the account has bought 10 credits |
   | `APPLE_BUNDLE_ID` | Your app's bundle identifier |
   | `USDA_API_KEY` | Optional. A free key from [fdc.nal.usda.gov](https://fdc.nal.usda.gov/api-key-signup) |

4. Deploy, then put the deployment URL in `Leo/App/AppConfig.swift` → `apiBaseURL`.

`Backend/README.md` lists every route and the optional settings: FatSecret, Tavily web search, model choice and daily limits.

> [!IMPORTANT]
> Never set `LEO_MOCK`, `LEO_DEV_AUTH` or `LEO_APP_TOKEN` in production.

## Project layout

```
Leo/                      iOS app (SwiftUI + SwiftData)
├─ App/                   entry point, AppConfig (server URL), haptics
├─ Model/                 Meal, FoodItem, MealKind, Profile, EnergyPlan
├─ Services/              API client, sync, estimates, food database, HealthKit,
│                         dictation, reminders, CSV export, stats, sample data
└─ Views/
   ├─ Journal/            day page, composer, calendar, week strip, meal rows
   ├─ Entry/              entry editor, Build a Meal, food search, barcode, saved meals
   ├─ Nutrition/          food editor, goal bar, AI consent
   ├─ Goals/              goals, plan, macro split, health profile, weight tracking
   ├─ Insights/           streaks and charts
   ├─ Settings/           account, reminders, export, about
   └─ Components/         shared styles and layout helpers
LeoWidget/                Home Screen and Lock Screen widgets (WidgetKit extension)
Shared/                   code used by both the app and the widgets (today's snapshot, widget views)
Config/                   widget Info.plist and entitlements
Backend/                  Vercel functions (Node + TypeScript)
├─ api/                   one file per route
├─ src/                   auth, db, sync, estimate, foods, cache
└─ scripts/               set-secrets.sh, set-invite-code.sh
docs/screenshots/         images used in this README
PRIVACY.md                privacy policy text
RELEASE_CHECKLIST.md      steps for an App Store release
```

## Privacy

- Meals are stored on the device first. Sync only runs after you sign in with Apple.
- AI estimates are only sent after you agree to it in the app (the AI consent sheet).
- No ads, analytics or third-party tracking SDKs.
- In Settings you can export everything to CSV or delete your account and all its data.

See [PRIVACY.md](PRIVACY.md) for the full policy.

## Troubleshooting

| Problem | Fix |
|---|---|
| Estimates spin forever in the Simulator | The backend isn't running. Start both terminals from step 3. |
| "No Accounts" or signing errors | Add your Apple ID in Xcode → Settings → Accounts, then choose your team in Signing & Capabilities. |
| The app won't open on the phone after a week | The free signing has expired. Press **Run** in Xcode again. |
| `ECONNREFUSED 127.0.0.1:5544` | Start the local database with `npm run db:local`. |
| A white screen for a few seconds on first launch | This is normal in the Simulator while SwiftData opens the store. |
