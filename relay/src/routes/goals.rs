//! Goals CRUD.
//! GET  /goals       → list user's goals
//! POST /goals       → create new goal
//! DEL  /goals/:id   → delete goal

use axum::{
    extract::{Path, State},
    http::StatusCode,
    Extension, Json,
};
use std::sync::Arc;

use crate::{
    db::{Goal, NewGoal},
    middleware::UserId,
    AppState,
};

pub async fn list(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<UserId>,
) -> Result<Json<Vec<Goal>>, StatusCode> {
    let goals = state
        .db
        .list_goals(&user.0)
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;
    Ok(Json(goals))
}

pub async fn create(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<UserId>,
    Json(body): Json<NewGoal>,
) -> Result<(StatusCode, Json<Goal>), StatusCode> {
    // Basic validation
    if body.name.trim().is_empty() {
        return Err(StatusCode::BAD_REQUEST);
    }
    match body.kind.as_str() {
        "daily" | "weekly" | "oneshot" | "streak" => {}
        _ => return Err(StatusCode::BAD_REQUEST),
    }

    let goal = state
        .db
        .insert_goal(&user.0, &body)
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;
    Ok((StatusCode::CREATED, Json(goal)))
}

pub async fn delete(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<UserId>,
    Path(id): Path<String>,
) -> Result<StatusCode, StatusCode> {
    let deleted = state
        .db
        .delete_goal(&user.0, &id)
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;
    if deleted {
        Ok(StatusCode::NO_CONTENT)
    } else {
        Err(StatusCode::NOT_FOUND)
    }
}
