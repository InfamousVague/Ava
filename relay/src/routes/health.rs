use axum::{http::StatusCode, Json};
use serde_json::json;

pub async fn health() -> (StatusCode, Json<serde_json::Value>) {
    (
        StatusCode::OK,
        Json(json!({
            "status": "ok",
            "service": "ava-relay",
            "version": env!("CARGO_PKG_VERSION"),
        })),
    )
}
