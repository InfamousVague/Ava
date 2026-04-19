//! POST /auth/apple — exchange a Sign-in-with-Apple identity token for an API token.
//!
//! Called by both the iPhone app and the Watch. The same Apple user_id resolves
//! to the same user_id row; each device gets its own session token.

use axum::{extract::State, http::StatusCode, Json};
use serde::{Deserialize, Serialize};
use std::sync::Arc;

use crate::{auth, AppState};

#[derive(Debug, Deserialize)]
pub struct AppleSignInRequest {
    pub identity_token: String,
    /// 'iphone' | 'watch' — used for UX in the device management view.
    pub device_label: String,
}

#[derive(Debug, Serialize)]
pub struct AppleSignInResponse {
    /// Raw token — device keeps this in the Keychain and sends in Authorization.
    pub token: String,
    pub user_id: String,
}

pub async fn apple_sign_in(
    State(state): State<Arc<AppState>>,
    Json(body): Json<AppleSignInRequest>,
) -> Result<Json<AppleSignInResponse>, StatusCode> {
    let claims = state
        .apple
        .verify(&body.identity_token)
        .await
        .map_err(|e| {
            tracing::warn!("Apple token verify failed: {}", e);
            StatusCode::UNAUTHORIZED
        })?;

    let user_id = state
        .db
        .find_or_create_user(&claims.sub, claims.email.as_deref())
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    let raw_token = auth::generate_token();
    let hash = auth::hash_token(&raw_token);
    state
        .db
        .store_session(&user_id, &body.device_label, &hash)
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;

    tracing::info!("apple sign-in user={} device={}", &user_id[..8], body.device_label);
    Ok(Json(AppleSignInResponse {
        token: raw_token,
        user_id,
    }))
}
