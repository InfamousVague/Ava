//! Request middleware — primarily the Bearer-token auth guard.

use axum::{
    extract::{Request, State},
    http::StatusCode,
    middleware::Next,
    response::Response,
};
use std::sync::Arc;

use crate::{auth, AppState};

/// Extract the `Authorization: Bearer <token>` header, look up the user, and
/// stash the user_id in request extensions so handlers can read it cheaply.
pub async fn require_user(
    State(state): State<Arc<AppState>>,
    mut request: Request,
    next: Next,
) -> Result<Response, StatusCode> {
    let header = request
        .headers()
        .get("authorization")
        .and_then(|h| h.to_str().ok())
        .ok_or(StatusCode::UNAUTHORIZED)?;

    let token = header
        .strip_prefix("Bearer ")
        .ok_or(StatusCode::UNAUTHORIZED)?;

    let hash = auth::hash_token(token);
    let user_id = state
        .db
        .user_for_token(&hash)
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?
        .ok_or(StatusCode::UNAUTHORIZED)?;

    request.extensions_mut().insert(UserId(user_id));
    Ok(next.run(request).await)
}

/// Wrapper around the authenticated user id. Handlers read via `Extension<UserId>`.
#[derive(Clone, Debug)]
pub struct UserId(pub String);
