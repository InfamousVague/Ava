use chrono::Utc;
use rusqlite::{params, Connection};
use std::sync::{Arc, Mutex};
use uuid::Uuid;

/// Thread-safe wrapper around a single SQLite connection.
///
/// Mutex is fine for a single-tenant / low-QPS service like this. If we ever
/// need real concurrency we'd swap in a connection pool (`r2d2_sqlite`).
#[derive(Clone)]
pub struct Database {
    inner: Arc<Mutex<Connection>>,
}

impl Database {
    pub fn open(path: &str) -> anyhow::Result<Self> {
        let conn = Connection::open(path)?;
        conn.execute_batch("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;")?;
        let db = Database {
            inner: Arc::new(Mutex::new(conn)),
        };
        db.run_migrations()?;
        Ok(db)
    }

    fn run_migrations(&self) -> anyhow::Result<()> {
        // For now, a single baked-in migration. When we add more, track applied
        // versions in a `schema_migrations` table.
        let sql = include_str!("../migrations/001_initial.sql");
        self.inner.lock().unwrap().execute_batch(sql)?;
        Ok(())
    }

    // -- Users --------------------------------------------------------------

    pub fn find_or_create_user(
        &self,
        apple_user_id: &str,
        email: Option<&str>,
    ) -> anyhow::Result<String> {
        let conn = self.inner.lock().unwrap();

        if let Ok(id) = conn.query_row(
            "SELECT id FROM users WHERE apple_user_id = ?1",
            params![apple_user_id],
            |row| row.get::<_, String>(0),
        ) {
            return Ok(id);
        }

        let id = Uuid::new_v4().to_string();
        let now = Utc::now().timestamp();
        conn.execute(
            "INSERT INTO users (id, apple_user_id, email, created_at, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?4)",
            params![id, apple_user_id, email, now],
        )?;
        Ok(id)
    }

    // -- Sessions -----------------------------------------------------------

    pub fn store_session(
        &self,
        user_id: &str,
        device_label: &str,
        token_hash: &str,
    ) -> anyhow::Result<String> {
        let conn = self.inner.lock().unwrap();
        let id = Uuid::new_v4().to_string();
        let now = Utc::now().timestamp();
        conn.execute(
            "INSERT INTO sessions (id, user_id, device_label, token_hash, created_at, last_seen_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?5)",
            params![id, user_id, device_label, token_hash, now],
        )?;
        Ok(id)
    }

    /// Look up user_id from an API token hash and bump last_seen_at.
    pub fn user_for_token(&self, token_hash: &str) -> anyhow::Result<Option<String>> {
        let conn = self.inner.lock().unwrap();
        let row: Option<(String, String)> = conn
            .query_row(
                "SELECT id, user_id FROM sessions WHERE token_hash = ?1",
                params![token_hash],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)),
            )
            .ok();

        if let Some((session_id, user_id)) = row {
            let now = Utc::now().timestamp();
            conn.execute(
                "UPDATE sessions SET last_seen_at = ?1 WHERE id = ?2",
                params![now, session_id],
            )?;
            return Ok(Some(user_id));
        }
        Ok(None)
    }

    // -- Goals --------------------------------------------------------------

    pub fn list_goals(&self, user_id: &str) -> anyhow::Result<Vec<Goal>> {
        let conn = self.inner.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT id, name, kind, source, metric, comparison, threshold,
                    deadline_local, enabled, created_at, updated_at
             FROM goals WHERE user_id = ?1 ORDER BY created_at ASC",
        )?;

        let rows = stmt.query_map(params![user_id], Goal::from_row)?;
        Ok(rows.filter_map(Result::ok).collect())
    }

    pub fn insert_goal(&self, user_id: &str, g: &NewGoal) -> anyhow::Result<Goal> {
        let conn = self.inner.lock().unwrap();
        let id = Uuid::new_v4().to_string();
        let now = Utc::now().timestamp();
        conn.execute(
            "INSERT INTO goals (id, user_id, name, kind, source, metric, comparison,
                                threshold, deadline_local, enabled, created_at, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, 1, ?10, ?10)",
            params![
                id, user_id, g.name, g.kind, g.source, g.metric, g.comparison,
                g.threshold, g.deadline_local, now
            ],
        )?;
        Ok(Goal {
            id,
            name: g.name.clone(),
            kind: g.kind.clone(),
            source: g.source.clone(),
            metric: g.metric.clone(),
            comparison: g.comparison.clone(),
            threshold: g.threshold,
            deadline_local: g.deadline_local.clone(),
            enabled: true,
            created_at: now,
            updated_at: now,
        })
    }

    pub fn delete_goal(&self, user_id: &str, goal_id: &str) -> anyhow::Result<bool> {
        let conn = self.inner.lock().unwrap();
        let affected = conn.execute(
            "DELETE FROM goals WHERE id = ?1 AND user_id = ?2",
            params![goal_id, user_id],
        )?;
        Ok(affected > 0)
    }

    // -- Stat snapshot ------------------------------------------------------

    pub fn get_stat_snapshot_today(
        &self,
        user_id: &str,
        date: &str,
    ) -> anyhow::Result<Option<StatSnapshot>> {
        let conn = self.inner.lock().unwrap();
        let row = conn
            .query_row(
                "SELECT nutrition, fitness, focus, rest, streak_days
                 FROM stat_snapshots WHERE user_id = ?1 AND date = ?2",
                params![user_id, date],
                |r| {
                    Ok(StatSnapshot {
                        date: date.to_string(),
                        nutrition: r.get(0)?,
                        fitness: r.get(1)?,
                        focus: r.get(2)?,
                        rest: r.get(3)?,
                        streak_days: r.get(4)?,
                    })
                },
            )
            .ok();
        Ok(row)
    }

    pub fn upsert_stat_snapshot(&self, user_id: &str, s: &StatSnapshot) -> anyhow::Result<()> {
        let conn = self.inner.lock().unwrap();
        let now = Utc::now().timestamp();
        let id = Uuid::new_v4().to_string();
        conn.execute(
            "INSERT INTO stat_snapshots (id, user_id, date, nutrition, fitness, focus, rest,
                                         streak_days, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)
             ON CONFLICT(user_id, date) DO UPDATE SET
               nutrition = excluded.nutrition,
               fitness = excluded.fitness,
               focus = excluded.focus,
               rest = excluded.rest,
               streak_days = excluded.streak_days,
               updated_at = excluded.updated_at",
            params![
                id, user_id, s.date, s.nutrition, s.fitness, s.focus, s.rest,
                s.streak_days, now
            ],
        )?;
        Ok(())
    }
}

// -- DTOs --------------------------------------------------------------------

#[derive(Debug, serde::Serialize, serde::Deserialize)]
pub struct Goal {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub source: String,
    pub metric: String,
    pub comparison: String,
    pub threshold: f64,
    pub deadline_local: Option<String>,
    pub enabled: bool,
    pub created_at: i64,
    pub updated_at: i64,
}

impl Goal {
    fn from_row(row: &rusqlite::Row) -> rusqlite::Result<Self> {
        Ok(Goal {
            id: row.get(0)?,
            name: row.get(1)?,
            kind: row.get(2)?,
            source: row.get(3)?,
            metric: row.get(4)?,
            comparison: row.get(5)?,
            threshold: row.get(6)?,
            deadline_local: row.get(7)?,
            enabled: row.get::<_, i32>(8)? != 0,
            created_at: row.get(9)?,
            updated_at: row.get(10)?,
        })
    }
}

#[derive(Debug, serde::Deserialize)]
pub struct NewGoal {
    pub name: String,
    pub kind: String,
    pub source: String,
    pub metric: String,
    pub comparison: String,
    pub threshold: f64,
    pub deadline_local: Option<String>,
}

#[derive(Debug, serde::Serialize, serde::Deserialize, Clone)]
pub struct StatSnapshot {
    pub date: String,
    pub nutrition: f64,
    pub fitness: f64,
    pub focus: f64,
    pub rest: f64,
    pub streak_days: i64,
}
