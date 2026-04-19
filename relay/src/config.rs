use serde::Deserialize;
use std::path::Path;

#[derive(Debug, Deserialize, Clone)]
pub struct RelayConfig {
    pub server: ServerConfig,
    pub auth: AuthConfig,
    #[serde(default)]
    pub integrations: IntegrationsConfig,
}

#[derive(Debug, Deserialize, Clone)]
pub struct ServerConfig {
    pub bind: String,
    pub db_path: String,
}

#[derive(Debug, Deserialize, Clone)]
pub struct AuthConfig {
    pub apple_bundle_id: String,
}

#[derive(Debug, Deserialize, Clone, Default)]
pub struct IntegrationsConfig {
    #[serde(default)]
    pub github: OAuthCreds,
    #[serde(default)]
    pub notion: OAuthCreds,
    #[serde(default)]
    pub macrofactor: OAuthCreds,
    #[serde(default)]
    pub myfitnesspal: MfpConfig,
}

#[derive(Debug, Deserialize, Clone, Default)]
pub struct OAuthCreds {
    #[serde(default)]
    pub client_id: String,
    #[serde(default)]
    pub client_secret: String,
    #[serde(default)]
    pub redirect_uri: String,
}

#[derive(Debug, Deserialize, Clone, Default)]
pub struct MfpConfig {
    #[serde(default)]
    pub enabled: bool,
}

impl RelayConfig {
    pub fn load(path: impl AsRef<Path>) -> anyhow::Result<Self> {
        let text = std::fs::read_to_string(&path)?;
        Ok(toml::from_str(&text)?)
    }
}
