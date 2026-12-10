use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

use crate::{MediaKind, MediaRef};

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExtensionCapabilities {
    #[serde(default)]
    pub login: bool,
    #[serde(default)]
    pub account_history: bool,
    #[serde(default)]
    pub push_progress: bool,
    #[serde(default)]
    pub schedule: bool,
    #[serde(default)]
    pub related: bool,
    #[serde(default)]
    pub filters: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SettingFieldKind {
    Text,
    Url,
    Toggle,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExtensionSettingDef {
    pub key: String,
    pub label: String,
    pub description: Option<String>,
    pub default_value: String,
    pub kind: SettingFieldKind,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExtensionManifest {
    pub id: String,
    pub name: String,
    pub version: String,
    pub lang: String,
    pub kinds: Vec<MediaKind>,
    #[serde(default)]
    pub capabilities: ExtensionCapabilities,
    pub default_base_url: String,
    #[serde(default)]
    pub icon_url: Option<String>,
    #[serde(default)]
    pub settings: Vec<ExtensionSettingDef>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FilterKind {
    Select,
    MultiSelect,
    Toggle,
    Text,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FilterOption {
    pub value: String,
    pub label: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FilterDef {
    pub key: String,
    pub label: String,
    pub kind: FilterKind,
    #[serde(default)]
    pub options: Vec<FilterOption>,
    #[serde(default)]
    pub default_value: String,
    #[serde(default)]
    pub placeholder: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeSection {
    pub title: String,
    pub items: Vec<MediaRef>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ScheduleDay {
    pub weekday: String,
    pub items: Vec<MediaRef>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExtensionErrorKind {
    Network,
    Parse,
    AuthRequired,
    Challenge,
    NotFound,
    Unsupported,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExtensionError {
    pub kind: ExtensionErrorKind,
    pub message: String,
}

impl ExtensionError {
    pub fn new(kind: ExtensionErrorKind, message: impl Into<String>) -> Self {
        Self {
            kind,
            message: message.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ExtensionEnvelope<T> {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub ok: Option<T>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<ExtensionError>,
}

impl<T> ExtensionEnvelope<T> {
    pub fn success(value: T) -> Self {
        Self {
            ok: Some(value),
            error: None,
        }
    }

    pub fn failure(err: ExtensionError) -> Self {
        Self {
            ok: None,
            error: Some(err),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HttpRequest {
    pub method: String,
    pub url: String,
    #[serde(default)]
    pub headers: Vec<(String, String)>,
    #[serde(default)]
    pub body: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HttpResponse {
    pub status: u16,
    #[serde(default)]
    pub headers: Vec<(String, String)>,
    pub body: String,
    #[serde(default)]
    pub body_base64: Option<String>,
    pub final_url: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PageInput {
    pub page: u32,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SearchInput {
    pub query: String,
    #[serde(default)]
    pub filters: BTreeMap<String, String>,
    pub page: u32,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct IdInput {
    pub id: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LoginInfo {
    pub login_url: String,
    pub success_url_contains: Option<String>,
    pub session_cookie_name: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AccountHistoryItem {
    pub media: MediaRef,
    pub episode_id: Option<String>,
    pub episode_number: Option<f32>,
    pub episode_title: Option<String>,
    pub position_ms: Option<i64>,
    pub watched_at: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PushProgressInput {
    pub episode_id: String,
    pub position_ms: i64,
    pub duration_ms: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RepoExtensionEntry {
    pub id: String,
    pub name: String,
    pub version: String,
    pub abi_version: u32,
    pub kinds: Vec<MediaKind>,
    #[serde(default)]
    pub icon_url: Option<String>,
    pub url_wasm: String,
    pub sha256: String,
    pub signature: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RepoIndex {
    pub name: String,
    pub public_key: String,
    pub extensions: Vec<RepoExtensionEntry>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExtensionHealthStatus {
    Healthy,
    Degraded,
    NeedsAppUpdate,
}
