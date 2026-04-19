//! Token generation + hashing + Sign-in-with-Apple JWT verification.
//!
//! Adapted from the tap/stash relay pattern. Raw session tokens are generated
//! here, returned to the device, and stored hashed server-side (SHA-256).
//! Device must present the raw token on every request; we rehash and look up.

use base64::Engine;
use rand::RngCore;
use sha2::{Digest, Sha256};

pub mod apple;

/// Generate a random 32-byte token, base64url-encoded. ~43 chars.
pub fn generate_token() -> String {
    let mut bytes = [0u8; 32];
    rand::thread_rng().fill_bytes(&mut bytes);
    base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(bytes)
}

/// Hash a raw token to what we store in the DB.
pub fn hash_token(token: &str) -> String {
    let mut h = Sha256::new();
    h.update(token.as_bytes());
    base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(h.finalize())
}
