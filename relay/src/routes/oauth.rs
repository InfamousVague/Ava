//! OAuth flow stubs. Fully implemented per-provider in Step 6–9.
//!
//! Flow sketch:
//!   1. iPhone calls POST /oauth/:provider/start → we return the auth URL.
//!   2. iPhone opens ASWebAuthenticationSession to that URL; provider
//!      redirects to our registered callback.
//!   3. GET /oauth/:provider/callback → exchange code → encrypt + store.
//!
//! For now these return 501 so the client code can shape itself around the API.

use axum::{extract::Path, http::StatusCode, Json};
use serde_json::json;

pub async fn start(Path(provider): Path<String>) -> Result<Json<serde_json::Value>, StatusCode> {
    tracing::info!("oauth start stub: {}", provider);
    Err(StatusCode::NOT_IMPLEMENTED)
}

pub async fn callback(Path(provider): Path<String>) -> Result<Json<serde_json::Value>, StatusCode> {
    tracing::info!("oauth callback stub: {}", provider);
    Err(StatusCode::NOT_IMPLEMENTED)
}

pub async fn list() -> Json<serde_json::Value> {
    // Placeholder: later returns connected providers + their health.
    Json(json!({ "providers": [] }))
}
