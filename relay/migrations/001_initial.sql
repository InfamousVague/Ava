-- Ava Relay initial schema.

CREATE TABLE IF NOT EXISTS users (
    id TEXT PRIMARY KEY,
    apple_user_id TEXT UNIQUE NOT NULL,
    email TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

-- Per-device API tokens. A user may have multiple (iPhone + Watch).
-- `token_hash` is SHA-256 of the raw token. Raw tokens are never stored.
CREATE TABLE IF NOT EXISTS sessions (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    device_label TEXT NOT NULL, -- e.g. "watch", "iphone"
    token_hash TEXT NOT NULL UNIQUE,
    created_at INTEGER NOT NULL,
    last_seen_at INTEGER NOT NULL,
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

-- OAuth tokens per integration per user. Encrypted at rest (AES-GCM).
CREATE TABLE IF NOT EXISTS integration_tokens (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    provider TEXT NOT NULL,     -- 'github' | 'notion' | 'macrofactor' | 'myfitnesspal'
    access_token BLOB NOT NULL, -- encrypted
    refresh_token BLOB,         -- encrypted
    expires_at INTEGER,
    scope TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    UNIQUE (user_id, provider),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

-- Goals are per-user and drive the stat engine + notifications.
CREATE TABLE IF NOT EXISTS goals (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    name TEXT NOT NULL,              -- user-facing; Ava references this in sass
    kind TEXT NOT NULL,              -- 'daily'|'weekly'|'oneshot'|'streak'
    source TEXT NOT NULL,            -- 'healthkit'|'github'|'notion'|'macrofactor'|'manual'
    metric TEXT NOT NULL,            -- 'commits'|'steps'|'calories_delta'|'tasks_closed'|...
    comparison TEXT NOT NULL,        -- '>='|'<='|'=='
    threshold REAL NOT NULL,
    deadline_local TEXT,             -- 'HH:MM' for daily; date for oneshot
    enabled INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

-- Daily stat snapshots (what the Watch HUD shows). Computed by the evaluator.
CREATE TABLE IF NOT EXISTS stat_snapshots (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    date TEXT NOT NULL,              -- 'YYYY-MM-DD' local to user
    nutrition REAL NOT NULL DEFAULT 0,
    fitness REAL NOT NULL DEFAULT 0,
    focus REAL NOT NULL DEFAULT 0,
    rest REAL NOT NULL DEFAULT 0,
    streak_days INTEGER NOT NULL DEFAULT 0,
    updated_at INTEGER NOT NULL,
    UNIQUE (user_id, date),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

-- Goal evaluation results (what we push on a reactive nudge).
CREATE TABLE IF NOT EXISTS goal_events (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    goal_id TEXT NOT NULL,
    date TEXT NOT NULL,
    status TEXT NOT NULL,           -- 'hit'|'miss'|'at_risk'|'pending'
    observed REAL,
    created_at INTEGER NOT NULL,
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
    FOREIGN KEY (goal_id) REFERENCES goals(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_sessions_user ON sessions(user_id);
CREATE INDEX IF NOT EXISTS idx_integrations_user ON integration_tokens(user_id);
CREATE INDEX IF NOT EXISTS idx_goals_user ON goals(user_id);
CREATE INDEX IF NOT EXISTS idx_snapshots_user_date ON stat_snapshots(user_id, date);
CREATE INDEX IF NOT EXISTS idx_events_user_date ON goal_events(user_id, date);
