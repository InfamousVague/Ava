//! Ava Relay — backend for the Ava Watch + iPhone apps.
//!
//! Designed to run on mattssoftware behind a TLS-terminating reverse proxy.
//! Heavily inspired by the tap/stash relay patterns.

mod auth;
mod config;
mod db;
mod middleware;
mod routes;

use axum::{
    middleware::from_fn_with_state,
    routing::{delete, get, post},
    Router,
};
use std::sync::Arc;
use tower_http::{cors::CorsLayer, trace::TraceLayer};
use tracing_subscriber::EnvFilter;

use crate::auth::apple::AppleVerifier;
use crate::config::RelayConfig;
use crate::db::Database;

pub struct AppState {
    pub db: Database,
    pub config: RelayConfig,
    pub apple: AppleVerifier,
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(
            EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("ava_relay=info")),
        )
        .init();

    let config_path =
        std::env::var("AVA_RELAY_CONFIG").unwrap_or_else(|_| "relay.toml".to_string());
    let config = RelayConfig::load(&config_path)?;
    tracing::info!("config loaded from {}", config_path);

    let db = Database::open(&config.server.db_path)?;
    tracing::info!("db ready at {}", config.server.db_path);

    let apple = AppleVerifier::new(config.auth.apple_bundle_id.clone());
    apple.refresh_jwks().await?;
    tracing::info!("apple jwks fetched");

    let state = Arc::new(AppState { db, config: config.clone(), apple });

    let public = Router::new()
        .route("/health", get(routes::health::health))
        .route("/auth/apple", post(routes::auth_routes::apple_sign_in));

    let protected = Router::new()
        .route("/stats/today", get(routes::stats::today))
        .route("/goals", get(routes::goals::list).post(routes::goals::create))
        .route("/goals/:id", delete(routes::goals::delete))
        .route("/integrations", get(routes::oauth::list))
        .route("/oauth/:provider/start", post(routes::oauth::start))
        .route("/oauth/:provider/callback", get(routes::oauth::callback))
        .layer(from_fn_with_state(state.clone(), middleware::require_user));

    let app = Router::new()
        .merge(public)
        .merge(protected)
        .layer(CorsLayer::permissive())
        .layer(TraceLayer::new_for_http())
        .with_state(state);

    let listener = tokio::net::TcpListener::bind(&config.server.bind).await?;
    tracing::info!("listening on {}", config.server.bind);
    axum::serve(listener, app).await?;
    Ok(())
}
