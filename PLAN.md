# Ava — Product Plan

Mean-but-caring virtual pet on Apple Watch that nags you through your self-improvement goals by syncing real data from your life (health, code, tasks, calories, gaming). Works on cellular without the phone via a relay on mattssoftware.

---

## 1. Product Vision

Ava is a Tamagotchi with stakes. Your real data → her stats → her reactions. Miss your goals and she gets tired, cranky, and bored. Hit your streaks and she brightens up. Tsundere tone: gruff by default, warms up when you're reliable.

**Core promise:** accountability partner + emotional stakes. Stats are grounded in integrations (not self-reported) so she always has a sharp opinion.

---

## 2. Stats Model

Four gauges replace the current (food/love/energy/mystery) set. All are scored 0–100 each day.

| Stat | Formula (V1) | Data source |
|---|---|---|
| **Nutrition** | `clamp(calories_eaten / daily_target, 0, 1) * 100` | MacroFactor API preferred; MyFitnessPal as fragile fallback |
| **Fitness** | Weighted avg of `steps/goal`, `activeMinutes/goal`, `activeCal/goal` | HealthKit (on-watch) |
| **Focus** | Daily-normalized activity score from GitHub events + Notion edits + non-meeting calendar hours | GitHub + Notion + Calendar via relay |
| **Rest** | `last_night_sleep_hours / target` (target default 8h) | HealthKit sleep analysis |

**Streak Days** replaces Age. Counter of consecutive days where *all four* stats hit their minimum threshold (default 60). Break = visible drop-to-0 animation.

### Stat → Animation mapping

The 23 pre-rendered loops map to stat state. When the animator isn't busy with a reactive gesture (yes/no/laughing on event), it idles to one of:

| Condition | Animation |
|---|---|
| All stats ≥ 75, streak ≥ 7 | `happy`, `excited` (weighted random) |
| All stats ≥ 60 | `idle`, `idle_talking` when speaking |
| Rest < 40 | `tired`, `yawning`, `sleeping` if < 20 |
| Nutrition < 40 | `bored`, `grumpy` |
| Fitness < 40 | `bored`, `sad` |
| Focus < 40 | `bored`, `confused` |
| Two or more stats < 30 | `crying`, `sad`, `grumpy` |
| Streak broken today | `crying` |
| New record streak | `love`, `laughing` |

Reactive gestures fire on events regardless of idle state:
- Goal completed → `yes` (2s) → resume idle
- Goal failed at deadline → `no` (2s)
- Big stat boost (>15 in a day) → `happy` (4s)
- Opening the app → `surprised` (1s)

---

## 3. Character / Voice

- **Personality:** Tsundere. Default: sarcastic, dismissive, occasional grudging respect. Warms up visibly when streak ≥ 14 days.
- **Chatter cadence:** Event-driven + idle line every 2–4 min while the app is foregrounded.
- **Lines:** Templated + parameterized. Each line has a stat-state precondition and a rotation cooldown. Goal-specific lines reference the goal by name ("still no commit? cool.").
- Evolve Ava's personality warmth over time by picking from increasingly "soft" line pools as streak grows.

---

## 4. Integrations

### V1 (ship first)

| Integration | Auth | Where | Use |
|---|---|---|---|
| **Apple Health** | HealthKit entitlement | on Watch | Fitness + Rest |
| **GitHub** | OAuth Device Flow | relay stores token | Focus, "commit daily" goals |
| **MacroFactor** | OAuth (preferred) | relay stores token | Nutrition |
| **MyFitnessPal** | unofficial API (fragile, accepted) | relay stores creds | Nutrition fallback |
| **Notion** | OAuth 2.0 | relay stores token | Focus, task-complete goals |

### V2 (after V1 lands)

- Calendar (EventKit for Apple; Google OAuth)
- Gaming: Steam Web API, Xbox via OpenXBL, PSN unofficial — drives **Leisure** check
- Todoist / Things / Reminders (alt task sources)
- Screen Time (Family Controls entitlement) — deferred

---

## 5. Architecture

```
┌────────────────┐   SiwA    ┌──────────────────────────┐   cellular    ┌──────────────┐
│   iPhone App   │◄─────────►│  mattssoftware relay     │◄─────────────►│  Watch App   │
│   (Swift/UIKit │           │  (Rust + axum + SQLite)  │               │  (SwiftUI)   │
│   + SwiftUI)   │           │                          │               │              │
└────────┬───────┘           │  • SiwA JWT verify       │               └──────┬───────┘
         │                   │  • OAuth token vault     │                      │
         │ OAuth flows       │    (AES-GCM encrypted)   │                      │ HealthKit
         │ to integrations   │  • Integration pollers   │                      │ (local)
         │                   │  • Goal evaluator        │                      │
         │                   │  • /stats aggregator     │                      │
         │                   │  • APNs push to Watch    │                      │
         │                   └──────────────────────────┘                      │
         │                                                                     │
         └─────────────────── WatchConnectivity (optional fast path) ──────────┘
```

**Auth:** Both devices SiwA into the relay independently. Apple ID is the user key. Watch holds its own session token so it talks to the relay over cellular without the phone.

**Relay stack** (matches `tap`/`stash`): Rust + axum + rusqlite + rustls. Sign-in with Apple JWT verification already exists there as a reference. Deploy via rsync-and-build-on-VPS pattern from `tap/deploy.sh`.

**Key relay routes (V1):**

```
POST  /auth/apple              # verify SiwA JWT → session token
POST  /auth/link               # second device links to same Apple ID
GET   /stats/today             # 4 current gauge values + streak
GET   /goals                   # list user goals
POST  /goals                   # create from template or custom
PATCH /goals/:id               # update
DELETE /goals/:id
POST  /oauth/:provider/start   # begin OAuth for github/notion/macrofactor
GET   /oauth/:provider/callback
GET   /integrations            # connected providers + health
POST  /events                  # Watch/iPhone reports user action (for activity)
```

**APNs:** push category `AVA_NUDGE` with payload carrying a sass line + which stat triggered it. Watch renders as notification.

---

## 6. Goals

### Types

- **Daily recurring** — "commit code", "under 2200 cal", "10k steps", "sleep 7h+", "deep work 2h"
- **Weekly recurring** — "workout 3x", "laundry once", "clear inbox"
- **One-shot with deadline** — "order dishwasher before Sunday", "finish Notion doc by Friday"
- **Habit streak (pure)** — "don't break the chain" variants of any daily

### Authoring

- **Template library** — ~30 curated templates grouped by category (Code / Fitness / Nutrition / Home / Ordering / Leisure / Sleep)
- **Custom** — pick data source → comparison → threshold → cadence
- **Profile presets on onboarding** — *Programmer*, *Lifter*, *Student*, *Writer*. Each seeds 5–7 goals.

Goal schema (relay DB):

```sql
CREATE TABLE goals (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  name TEXT NOT NULL,           -- "commit code" (shown in Ava's lines)
  kind TEXT NOT NULL,           -- 'daily'|'weekly'|'oneshot'|'streak'
  source TEXT NOT NULL,         -- 'healthkit'|'github'|'notion'|'macrofactor'|'manual'
  metric TEXT NOT NULL,         -- 'commits'|'steps'|'calories_delta'|...
  comparison TEXT NOT NULL,     -- '>='|'<='|'=='
  threshold REAL NOT NULL,
  deadline_local TEXT,          -- 'HH:MM' for daily; date for oneshot
  enabled INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER,
  updated_at INTEGER
);
```

---

## 7. Notifications

- **Scheduled:** morning check-in (~08:30) + evening reflection (~21:00), personality-aware copy
- **Reactive:** push when a daily goal has < 2h to deadline and is still failing
- **Streak alerts:** push when a streak ≥ 7 is about to break
- All nudges respect a per-user do-not-disturb window

---

## 8. Onboarding

1. **Welcome** — one sentence pitch, Ava does her `winking` animation
2. **Sign in with Apple**
3. **Pick a profile preset** — *Programmer / Lifter / Student / Writer / Skip*
4. **Connect core integrations** — Health (always), then 2–3 from GitHub/Notion/MFP based on preset
5. **Review seeded goals** — skim, toggle any off, set thresholds
6. **Done** — Ava's first roast based on current HealthKit data

iPhone-first. Watch inherits config via relay session.

---

## 9. Build Order

- [ ] **Step 1 — Stats rework (Watch)**
  Drop age/mood/evolution from `AvaState`. Add `Nutrition / Fitness / Focus / Rest / StreakDays`. Rewrite `StatsHUD` glyphs and `DetailedStatsView` rows. Placeholder values seeded locally.
- [ ] **Step 2 — Wire HealthKit (Watch)**
  HealthKit entitlement. Read steps, active cal, sleep analysis. Populate Fitness + Rest from real data. Stats → animation state machine ships here.
- [ ] **Step 3 — Conversation rework**
  Replace sass line array with stat-state-keyed line pools + goal-name templating. Warmth level modulates pool selection.
- [ ] **Step 4 — Relay scaffold** *(Rust, based on `tap`/`stash` template)*
  Cargo project. SQLite schema. `/auth/apple`, `/stats/today`, `/goals` endpoints. Stub integrations returning seeded data. Deploy via rsync to mattssoftware.
- [ ] **Step 5 — iPhone companion app**
  New target in project.yml: `Ava` iOS target. SwiftUI. SiwA. OAuth flows. Goal authoring UI. Template picker.
- [ ] **Step 6 — GitHub integration (relay)**
  OAuth device flow. Poll user events (push, PR, issue_close). Populate Focus stat contribution.
- [ ] **Step 7 — Notion integration (relay)**
  OAuth. Poll DB updates via search API. Contribution to Focus + task-complete goals.
- [ ] **Step 8 — MacroFactor integration (relay)**
  OAuth. Daily calorie log → Nutrition stat.
- [ ] **Step 9 — MyFitnessPal fallback**
  Unofficial API with login credentials stored AES-GCM. Accept fragility — log & show relay-side health status to user.
- [ ] **Step 10 — Goal engine (relay)**
  Evaluator cron that checks goals against integration data, updates stats, triggers APNs.
- [ ] **Step 11 — Profile presets + onboarding**
  iPhone wizard. Seeds goals based on preset.
- [ ] **V2 — Calendar, Gaming, alt task apps, Screen Time**

---

## 10. Open / later

- APNs cert/key provisioning for watch-only push
- MacroFactor API rate limits
- Pricing / if this ever ships publicly (single-user for now → free)
- Complications / watch faces
- Siri Shortcuts (log meal, log deep work, etc.)
