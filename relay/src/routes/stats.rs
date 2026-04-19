//! GET /stats/today — the Watch's main polling endpoint.
//! Returns the 4 gauges + streak count for today. For V1 we just return
//! whatever the evaluator last wrote to `stat_snapshots`; later the evaluator
//! runs periodically to keep this fresh.

use axum::{extract::State, http::StatusCode, Extension, Json};
use chrono::Local;
use std::sync::Arc;

use crate::{db::StatSnapshot, middleware::UserId, AppState};

pub async fn today(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<UserId>,
) -> Result<Json<StatSnapshot>, StatusCode> {
    let today_str = Local::now().format("%Y-%m-%d").to_string();
    let snap = state
        .db
        .get_stat_snapshot_today(&user.0, &today_str)
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    Ok(Json(snap.unwrap_or(StatSnapshot {
        date: today_str,
        nutrition: 0.0,
        fitness: 0.0,
        focus: 0.0,
        rest: 1.0, // same default as the Watch seeds
        streak_days: 0,
    })))
}
