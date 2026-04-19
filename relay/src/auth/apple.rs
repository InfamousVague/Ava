//! Sign-in-with-Apple identity token verification.
//!
//! Apple issues a signed JWT whose public keys are published at
//! https://appleid.apple.com/auth/keys (JWKS). We fetch those once at startup
//! (and refresh periodically), then verify the JWT signature + claims.

use base64::Engine;
use rsa::pkcs1v15::{Signature, VerifyingKey};
use rsa::signature::Verifier;
use rsa::BigUint;
use rsa::RsaPublicKey;
use serde::Deserialize;
use sha2::Sha256;
use std::sync::Arc;
use tokio::sync::RwLock;

const APPLE_JWKS_URL: &str = "https://appleid.apple.com/auth/keys";
const APPLE_ISSUER: &str = "https://appleid.apple.com";

#[derive(Clone)]
pub struct AppleVerifier {
    jwks: Arc<RwLock<Vec<AppleJwk>>>,
    expected_audience: String,
    http: reqwest::Client,
}

#[derive(Debug, Clone, Deserialize)]
struct AppleJwk {
    kid: String,
    kty: String,
    #[serde(rename = "use")]
    _use: Option<String>,
    alg: String,
    n: String,
    e: String,
}

#[derive(Debug, Deserialize)]
struct Jwks {
    keys: Vec<AppleJwk>,
}

#[derive(Debug, Deserialize)]
struct JwtHeader {
    kid: String,
    alg: String,
}

#[derive(Debug, Deserialize)]
pub struct AppleClaims {
    pub sub: String,
    pub iss: String,
    pub aud: String,
    pub exp: i64,
    pub email: Option<String>,
}

impl AppleVerifier {
    pub fn new(audience: impl Into<String>) -> Self {
        Self {
            jwks: Arc::new(RwLock::new(Vec::new())),
            expected_audience: audience.into(),
            http: reqwest::Client::new(),
        }
    }

    /// Fetch Apple's public keys. Call at startup and (ideally) on a schedule.
    pub async fn refresh_jwks(&self) -> anyhow::Result<()> {
        let res = self.http.get(APPLE_JWKS_URL).send().await?;
        let jwks: Jwks = res.json().await?;
        *self.jwks.write().await = jwks.keys;
        Ok(())
    }

    /// Verify an Apple identity token. Returns the validated claims on success.
    pub async fn verify(&self, token: &str) -> anyhow::Result<AppleClaims> {
        let parts: Vec<&str> = token.split('.').collect();
        if parts.len() != 3 {
            anyhow::bail!("Malformed JWT");
        }

        let header_bytes = base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(parts[0])?;
        let header: JwtHeader = serde_json::from_slice(&header_bytes)?;
        if header.alg != "RS256" {
            anyhow::bail!("Unsupported alg: {}", header.alg);
        }

        let jwks = self.jwks.read().await;
        let jwk = jwks
            .iter()
            .find(|k| k.kid == header.kid && k.kty == "RSA")
            .cloned()
            .ok_or_else(|| anyhow::anyhow!("No matching JWK for kid={}", header.kid))?;
        drop(jwks);

        // Verify signature
        let n = BigUint::from_bytes_be(
            &base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(&jwk.n)?,
        );
        let e = BigUint::from_bytes_be(
            &base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(&jwk.e)?,
        );
        let public_key = RsaPublicKey::new(n, e)?;
        let verifier: VerifyingKey<Sha256> = VerifyingKey::new(public_key);

        let signing_input = format!("{}.{}", parts[0], parts[1]);
        let sig_bytes = base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(parts[2])?;
        let signature = Signature::try_from(sig_bytes.as_slice())?;
        verifier
            .verify(signing_input.as_bytes(), &signature)
            .map_err(|e| anyhow::anyhow!("Signature verify failed: {}", e))?;

        // Validate claims
        let payload_bytes = base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(parts[1])?;
        let claims: AppleClaims = serde_json::from_slice(&payload_bytes)?;
        if claims.iss != APPLE_ISSUER {
            anyhow::bail!("Unexpected issuer: {}", claims.iss);
        }
        if claims.aud != self.expected_audience {
            anyhow::bail!("Unexpected audience: {}", claims.aud);
        }
        let now = chrono::Utc::now().timestamp();
        if claims.exp < now {
            anyhow::bail!("Token expired");
        }
        Ok(claims)
    }
}
