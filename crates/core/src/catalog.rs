//! Catalog of apps the engine can keep up to date. One TOML file per app.

use std::collections::{BTreeMap, HashSet};
use std::path::{Component, Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::Result;

/// One catalog entry.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct App {
    pub id: String,
    pub name: String,
    pub bundle_id: String,
    pub install_path: String,
    /// Where the latest version comes from. Managed entries have no source.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub version_source: Option<VersionSource>,
    #[serde(default)]
    pub download_url: DownloadUrls,
    /// Optional HTTP request headers for downloading the installer.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub download_headers: BTreeMap<String, String>,
    #[serde(default)]
    pub installer_type: InstallerType,
    /// Whether the app may be installed when absent. Defaults to `install`.
    #[serde(default, skip_serializing_if = "is_install_mode_default")]
    pub install_mode: InstallMode,
    /// A manager that owns this app. Managed entries are never installed or updated.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub managed_by: Option<ManagedBy>,
    #[serde(default)]
    pub expected_team_id: String,
    /// Which Info.plist version to compare. Defaults to the short version.
    #[serde(default, skip_serializing_if = "is_short_installed_version")]
    pub installed_version_key: InstalledVersionKey,
    /// Command and arguments used by `installed_version_key = "command"`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub version_command: Option<Vec<String>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sha256: Option<String>,
    /// SHA-256 for the arm64 artifact when it differs from `sha256`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sha256_arm64: Option<String>,
    /// SHA-256 for the x86_64 artifact when it differs from `sha256`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sha256_x86_64: Option<String>,
    /// SHA-256 for the universal artifact when it differs from `sha256`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sha256_universal: Option<String>,
    #[serde(default)]
    pub blocking_processes: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub min_os: Option<String>,
    /// Human-readable publisher, independent of the signing team.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub vendor: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub homepage_url: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub support_url: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub release_notes_url: Option<String>,
    /// HTTPS URL for the app's catalog logo.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub logo_url: Option<String>,
    /// SHA-256 of the logo bytes, 64 hex characters.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub logo_sha256: Option<String>,
    /// One of browser, developer_tool, security_agent, remote_access,
    /// communication, productivity or utility.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub category: Option<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub tags: Vec<String>,
    /// Release line such as stable, beta, esr or lts.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub channel: Option<String>,
    /// The vendor ships its own updater, so the engine should report rather
    /// than fight it.
    #[serde(default, skip_serializing_if = "is_false")]
    pub self_updating: bool,
    /// Package receipt identifier for install detection and uninstall.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pkg_receipt_id: Option<String>,
    #[serde(default, skip_serializing_if = "is_false")]
    pub requires_restart: bool,
    /// Apps to reopen after an update that closed them.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub relaunch_apps: Vec<String>,
    /// Vendor release date for the version this entry was verified against,
    /// in YYYY-MM-DD form.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub published_at: Option<String>,
    /// Last date the catalog job confirmed this entry, in YYYY-MM-DD form.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_verified_at: Option<String>,
    /// End of support date, in YYYY-MM-DD form.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub eol_date: Option<String>,
}

impl App {
    /// Basic sanity checks for an entry loaded from TOML.
    pub fn validate(&self) -> Result<()> {
        if self.id.trim().is_empty() {
            return Err("catalog entry has an empty id".into());
        }
        if self.name.trim().is_empty() {
            return Err(format!("{}: name is empty", self.id).into());
        }
        if self.bundle_id.trim().is_empty() {
            return Err(format!("{}: bundle_id is empty", self.id).into());
        }
        if !self.install_path.starts_with('/') {
            return Err(format!("{}: install_path must be absolute", self.id).into());
        }
        if Path::new(&self.install_path)
            .components()
            .any(|component| matches!(component, Component::ParentDir))
        {
            return Err(format!("{}: install_path must not contain '..'", self.id).into());
        }
        if self.managed_by.is_none() && self.expected_team_id.trim().is_empty() {
            return Err(format!("{}: expected_team_id is empty", self.id).into());
        }
        if self.managed_by.is_none() && self.download_url.is_empty() {
            return Err(format!("{}: at least one download_url is required", self.id).into());
        }
        for (name, value) in &self.download_headers {
            if reqwest::header::HeaderName::from_bytes(name.as_bytes()).is_err() {
                return Err(format!("{}: invalid download header name {name:?}", self.id).into());
            }
            if reqwest::header::HeaderValue::from_str(value).is_err() {
                return Err(
                    format!("{}: invalid download header value for {name:?}", self.id).into(),
                );
            }
        }
        for (field, value) in [
            ("sha256", self.sha256.as_deref()),
            ("sha256_arm64", self.sha256_arm64.as_deref()),
            ("sha256_x86_64", self.sha256_x86_64.as_deref()),
            ("sha256_universal", self.sha256_universal.as_deref()),
            ("logo_sha256", self.logo_sha256.as_deref()),
        ] {
            if let Some(value) = value {
                if !valid_sha256(value) {
                    return Err(format!("{}: {field} must be 64 hex characters", self.id).into());
                }
            }
        }
        for (field, value) in [
            ("published_at", self.published_at.as_deref()),
            ("last_verified_at", self.last_verified_at.as_deref()),
            ("eol_date", self.eol_date.as_deref()),
        ] {
            if let Some(value) = value {
                if !valid_date(value) {
                    return Err(format!("{}: {field} must look like YYYY-MM-DD", self.id).into());
                }
            }
        }
        if let Some(logo_url) = &self.logo_url {
            if !logo_url.starts_with("https://")
                || logo_url.trim() != logo_url
                || logo_url.chars().any(char::is_whitespace)
            {
                return Err(format!("{}: logo_url must be an https URL", self.id).into());
            }
        }
        if self.installed_version_key == InstalledVersionKey::Command
            && self
                .version_command
                .as_ref()
                .is_none_or(|command| command.is_empty() || command[0].trim().is_empty())
        {
            return Err(format!(
                "{}: version_command is required for installed_version_key = \"command\"",
                self.id
            )
            .into());
        }
        if let Some(version_source) = &self.version_source {
            if let VersionSource::SparkleFeed {
                prefer_build_version,
                ..
            } = version_source
            {
                let paired = matches!(
                    (prefer_build_version, self.installed_version_key),
                    (true, InstalledVersionKey::Bundle) | (false, InstalledVersionKey::Short)
                );
                if !paired {
                    return Err(format!(
                        "{}: sparkle prefer_build_version and installed_version_key must agree",
                        self.id
                    )
                    .into());
                }
            }
            version_source.validate(&self.id)?;
        } else if self.managed_by.is_none() {
            return Err(format!("{}: version_source is required", self.id).into());
        }
        Ok(())
    }

    /// The digest that matches the artifact for this architecture.
    ///
    /// An architecture-specific hash wins over the universal hash, which wins
    /// over the legacy single `sha256`. Entries that predate per-architecture
    /// hashes keep working.
    pub fn sha256_for_arch(&self, arch: &str) -> Option<&str> {
        match arch {
            "arm64" | "aarch64" => self
                .sha256_arm64
                .as_deref()
                .or(self.sha256_universal.as_deref())
                .or(self.sha256.as_deref()),
            "x86_64" | "x64" => self
                .sha256_x86_64
                .as_deref()
                .or(self.sha256_universal.as_deref())
                .or(self.sha256.as_deref()),
            _ => self.sha256_universal.as_deref().or(self.sha256.as_deref()),
        }
    }

    /// Whether the entry pins a digest for at least one artifact.
    pub fn has_pinned_digest(&self) -> bool {
        self.sha256.is_some()
            || self.sha256_arm64.is_some()
            || self.sha256_x86_64.is_some()
            || self.sha256_universal.is_some()
    }

    /// Where the app lives, optionally under the user's home in no-root mode.
    ///
    /// User mode fails closed when `HOME` is unset, and only maps paths under
    /// `/Applications/` into `~/Applications/`. It never falls back to a
    /// system path.
    pub fn install_path(&self, user_mode: bool) -> Result<PathBuf> {
        self.install_path_with_home(user_mode, std::env::var_os("HOME").map(PathBuf::from))
    }

    fn install_path_with_home(&self, user_mode: bool, home: Option<PathBuf>) -> Result<PathBuf> {
        if !user_mode {
            return Ok(PathBuf::from(&self.install_path));
        }

        let home = home.ok_or_else(|| {
            format!(
                "{}: HOME is not set; user mode cannot resolve ~/Applications",
                self.id
            )
        })?;
        let rest = self.install_path.strip_prefix("/Applications/").ok_or_else(|| {
            format!(
                "{}: install_path {} is not under /Applications, so it cannot be mapped to ~/Applications",
                self.id, self.install_path
            )
        })?;
        Ok(home.join("Applications").join(rest))
    }
}

/// Which Info.plist version scheme the catalog compares against.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum InstalledVersionKey {
    /// `CFBundleShortVersionString`, falling back to `CFBundleVersion`.
    #[default]
    Short,
    /// `CFBundleVersion`, for feeds that publish a build number.
    Bundle,
    /// `/usr/local/bin/node --version`, for the Node pkg layout.
    Node,
    /// `.../Versions/3.x/bin/python3 --version`, for python.org frameworks.
    Python,
    /// `Contents/Home/release`, for Temurin JDK pkg installs.
    Java,
    /// `Contents/Home/release`, normalised from `1.8.0_514` to `8.0.514`.
    Java8,
    /// Run `version_command` and read the first dotted version from its output.
    Command,
}

impl InstalledVersionKey {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Short => "short",
            Self::Bundle => "bundle",
            Self::Node => "node",
            Self::Python => "python",
            Self::Java => "java",
            Self::Java8 => "java8",
            Self::Command => "command",
        }
    }

    pub fn parse(value: &str) -> Option<Self> {
        let key = match value {
            "short" => Self::Short,
            "bundle" => Self::Bundle,
            "node" => Self::Node,
            "python" => Self::Python,
            "java" => Self::Java,
            "java8" => Self::Java8,
            "command" => Self::Command,
            _ => return None,
        };
        hammer_control_protocol::helper::SUPPORTED_INSTALLED_VERSION_KEYS
            .contains(&key.as_str())
            .then_some(key)
    }
}

/// The supported installer shapes.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum InstallerType {
    Dmg,
    #[default]
    Pkg,
    Zip,
    PkgInDmg,
    TarGz,
    PkgInZip,
    Tar,
    AppInDmgInZip,
    PkgInDmgInZip,
}

impl InstallerType {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Dmg => "dmg",
            Self::Pkg => "pkg",
            Self::Zip => "zip",
            Self::PkgInDmg => "pkg_in_dmg",
            Self::TarGz => "tar_gz",
            Self::PkgInZip => "pkg_in_zip",
            Self::Tar => "tar",
            Self::AppInDmgInZip => "app_in_dmg_in_zip",
            Self::PkgInDmgInZip => "pkg_in_dmg_in_zip",
        }
    }
}

/// Who owns an app that hammer-control must not install or update.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ManagedBy {
    Mdm,
    AppStore,
    Softwareupdate,
    /// Adobe Creative Cloud owns install and update for this app.
    CreativeCloud,
}

impl ManagedBy {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Mdm => "mdm",
            Self::AppStore => "app_store",
            Self::Softwareupdate => "softwareupdate",
            Self::CreativeCloud => "creative_cloud",
        }
    }
}

/// Whether a catalog app may be installed on a Mac that does not have it.
///
/// `update_only` entries are updated when present but never installed on a
/// clean Mac. This models the "allowed only where already installed" class in
/// an IT app matrix.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum InstallMode {
    /// Install when absent, update when present.
    #[default]
    Install,
    /// Update when present, never install when absent.
    UpdateOnly,
}

impl InstallMode {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Install => "install",
            Self::UpdateOnly => "update_only",
        }
    }
}

/// Download URLs, one per architecture. `universal` is the fallback.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadUrls {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub arm64: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub x86_64: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub universal: Option<String>,
}

impl DownloadUrls {
    /// Pick the best URL for an architecture such as `arm64` or `x86_64`.
    pub fn for_arch(&self, arch: &str) -> Option<&str> {
        match arch {
            "arm64" | "aarch64" => {
                non_empty(self.arm64.as_deref()).or_else(|| non_empty(self.universal.as_deref()))
            }
            "x86_64" | "x64" => {
                non_empty(self.x86_64.as_deref()).or_else(|| non_empty(self.universal.as_deref()))
            }
            _ => non_empty(self.universal.as_deref()),
        }
    }

    pub fn is_empty(&self) -> bool {
        self.arm64
            .as_deref()
            .is_none_or(|url| url.trim().is_empty())
            && self
                .x86_64
                .as_deref()
                .is_none_or(|url| url.trim().is_empty())
            && self
                .universal
                .as_deref()
                .is_none_or(|url| url.trim().is_empty())
    }
}

fn non_empty(value: Option<&str>) -> Option<&str> {
    value.filter(|url| !url.trim().is_empty())
}

fn is_short_installed_version(value: &InstalledVersionKey) -> bool {
    *value == InstalledVersionKey::Short
}

fn is_install_mode_default(value: &InstallMode) -> bool {
    *value == InstallMode::Install
}

fn is_false(value: &bool) -> bool {
    !*value
}

fn valid_sha256(value: &str) -> bool {
    value.len() == 64 && value.bytes().all(|byte| byte.is_ascii_hexdigit())
}

fn valid_date(value: &str) -> bool {
    let parts: Vec<&str> = value.split('-').collect();
    if parts.len() != 3
        || parts
            .iter()
            .any(|part| part.is_empty() || !part.chars().all(|c| c.is_ascii_digit()))
    {
        return false;
    }
    let year = parts[0].parse::<u32>().unwrap_or(0);
    let month = parts[1].parse::<u32>().unwrap_or(0);
    let day = parts[2].parse::<u32>().unwrap_or(0);
    year >= 1970 && (1..=12).contains(&month) && (1..=31).contains(&day)
}

/// Where the latest version comes from.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum VersionSource {
    /// Fetch JSON and read a string at a JSON Pointer such as `/current/version`.
    VendorJson {
        url: String,
        #[serde(default)]
        json_pointer: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        method: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        body: Option<String>,
        /// Extract the first dotted numeric version from the JSON value.
        ///
        /// Some vendors publish `9.6.0,46406` or `4.42,2026-12`. This keeps the
        /// comparable version and drops the build suffix.
        #[serde(default, skip_serializing_if = "is_false")]
        leading_version: bool,
        /// JSON Pointer to a download URL the nightly refresh should follow.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        download_url_pointer: Option<String>,
        /// HTTPS download URL template with a `{version}` placeholder filled
        /// from the raw value at `json_pointer` by the nightly refresh.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        download_url_template: Option<String>,
        /// Per-architecture download URL templates (`arm64`, `x86_64`, `universal`).
        #[serde(default, skip_serializing_if = "Option::is_none")]
        download_url_templates: Option<BTreeMap<String, String>>,
        /// Per-architecture JSON Pointers to download URLs (or template values).
        #[serde(default, skip_serializing_if = "Option::is_none")]
        download_url_pointers: Option<BTreeMap<String, String>>,
    },
    /// Read the first item of a Sparkle appcast.
    SparkleFeed {
        url: String,
        /// Prefer `sparkle:version` (a build number) over the short version.
        #[serde(default, skip_serializing_if = "is_false")]
        prefer_build_version: bool,
        /// The nightly refresh follows the latest enclosure URL and digest.
        #[serde(default, skip_serializing_if = "is_false")]
        use_enclosure_url: bool,
    },
    /// Follow no redirects and read the version from a header, `Location` by default.
    RedirectHeader {
        url: String,
        #[serde(default = "default_location_header")]
        header: String,
    },
    /// Read the version from a response body with a regular expression.
    Regex {
        url: String,
        pattern: String,
        /// Capture group holding the version; defaults to the first group.
        #[serde(default = "default_regex_group")]
        group: usize,
        /// HTTPS download URL template with a `{version}` placeholder filled
        /// from the capture group by the nightly refresh.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        download_url_template: Option<String>,
        /// Per-architecture download URL templates (`arm64`, `x86_64`, `universal`).
        #[serde(default, skip_serializing_if = "Option::is_none")]
        download_url_templates: Option<BTreeMap<String, String>>,
    },
    /// The version is part of a fixed URL.
    FixedUrl { url: String },
    /// A version pinned by the publisher, with no network request.
    FixedVersion { version: String },
}

impl VersionSource {
    fn validate(&self, app_id: &str) -> Result<()> {
        let url = match self {
            Self::VendorJson {
                url,
                json_pointer,
                method,
                body,
                leading_version: _,
                download_url_pointer,
                download_url_template,
                download_url_templates,
                download_url_pointers,
            } => {
                if !json_pointer.is_empty() && !json_pointer.starts_with('/') {
                    return Err(
                        format!("{app_id}: vendor_json json_pointer must start with '/'").into(),
                    );
                }
                if let Some(pointer) = download_url_pointer {
                    if !pointer.starts_with('/') {
                        return Err(format!(
                            "{app_id}: vendor_json download_url_pointer must start with '/'"
                        )
                        .into());
                    }
                }
                if let Some(template) = download_url_template {
                    validate_download_template(app_id, template)?;
                }
                if let Some(templates) = download_url_templates {
                    if templates.is_empty() {
                        return Err(format!(
                            "{app_id}: vendor_json download_url_templates is empty"
                        )
                        .into());
                    }
                    for (arch, template) in templates {
                        validate_arch(app_id, "download_url_templates", arch)?;
                        validate_download_template(app_id, template)?;
                    }
                }
                if let Some(pointers) = download_url_pointers {
                    if pointers.is_empty() {
                        return Err(format!(
                            "{app_id}: vendor_json download_url_pointers is empty"
                        )
                        .into());
                    }
                    for (arch, pointer) in pointers {
                        validate_arch(app_id, "download_url_pointers", arch)?;
                        if !pointer.starts_with('/') {
                            return Err(format!(
                                "{app_id}: vendor_json download_url_pointers.{arch} must start with '/'"
                            )
                            .into());
                        }
                    }
                }
                if let Some(method) = method {
                    match method.to_ascii_lowercase().as_str() {
                        "get" | "post" => {}
                        other => {
                            return Err(format!(
                                "{app_id}: vendor_json method must be get or post, got {other:?}"
                            )
                            .into())
                        }
                    }
                }
                if method
                    .as_deref()
                    .is_some_and(|method| method.eq_ignore_ascii_case("post"))
                    && body.as_deref().is_none_or(|body| body.trim().is_empty())
                {
                    return Err(format!("{app_id}: vendor_json POST requires a body").into());
                }
                if body.is_some()
                    && !method
                        .as_deref()
                        .is_some_and(|method| method.eq_ignore_ascii_case("post"))
                {
                    return Err(
                        format!("{app_id}: vendor_json body requires method = \"post\"").into(),
                    );
                }
                url
            }
            Self::SparkleFeed { url, .. } | Self::FixedUrl { url } => url,
            Self::FixedVersion { version } => {
                if version.trim().is_empty() {
                    return Err(format!("{app_id}: fixed_version version is empty").into());
                }
                return Ok(());
            }
            Self::RedirectHeader { url, header } => {
                if header.trim().is_empty() {
                    return Err(format!("{app_id}: redirect_header header is empty").into());
                }
                url
            }
            Self::Regex {
                url,
                pattern,
                group,
                download_url_template,
                download_url_templates,
            } => {
                if pattern.trim().is_empty() {
                    return Err(format!("{app_id}: regex pattern is empty").into());
                }
                let compiled = regex::Regex::new(pattern)
                    .map_err(|e| format!("{app_id}: invalid regex pattern: {e}"))?;
                if *group > compiled.captures_len().saturating_sub(1) {
                    return Err(format!(
                        "{app_id}: regex group {group} does not exist (pattern has {} capture group(s))",
                        compiled.captures_len().saturating_sub(1)
                    )
                    .into());
                }
                if let Some(template) = download_url_template {
                    validate_download_template(app_id, template)?;
                }
                if let Some(templates) = download_url_templates {
                    if templates.is_empty() {
                        return Err(
                            format!("{app_id}: regex download_url_templates is empty").into()
                        );
                    }
                    for (arch, template) in templates {
                        validate_arch(app_id, "download_url_templates", arch)?;
                        validate_download_template(app_id, template)?;
                    }
                }
                url
            }
        };
        if url.trim().is_empty() {
            return Err(format!("{app_id}: version_source url is empty").into());
        }
        Ok(())
    }
}

fn validate_arch(app_id: &str, field: &str, arch: &str) -> Result<()> {
    if !matches!(arch, "arm64" | "x86_64" | "universal") {
        return Err(
            format!("{app_id}: vendor_json {field} has unknown architecture {arch:?}").into(),
        );
    }
    Ok(())
}

fn validate_download_template(app_id: &str, template: &str) -> Result<()> {
    if !template.starts_with("https://") {
        return Err(format!(
            "{app_id}: vendor_json download URL template must start with https://"
        )
        .into());
    }
    if !template.contains("{version}") {
        return Err(format!(
            "{app_id}: vendor_json download URL template must contain {{version}}"
        )
        .into());
    }
    Ok(())
}

fn default_location_header() -> String {
    "location".into()
}

fn default_regex_group() -> usize {
    1
}

/// Load every `*.toml` file in `dir`, validate it, and sort by app id.
pub fn load_dir(dir: &Path) -> Result<Vec<App>> {
    let mut apps = Vec::new();
    let mut ids = HashSet::new();

    for entry in std::fs::read_dir(dir).map_err(|e| format!("{}: {e}", dir.display()))? {
        let path = entry?.path();
        if path.extension().is_none_or(|ext| ext != "toml") {
            continue;
        }
        let text =
            std::fs::read_to_string(&path).map_err(|e| format!("{}: {e}", path.display()))?;
        let app: App = toml::from_str(&text).map_err(|e| format!("{}: {e}", path.display()))?;
        app.validate()
            .map_err(|e| format!("{}: {e}", path.display()))?;
        if !ids.insert(app.id.clone()) {
            return Err(format!("{}: duplicate app id {:?}", path.display(), app.id).into());
        }
        apps.push(app);
    }

    apps.sort_by(|a, b| a.id.cmp(&b.id));
    Ok(apps)
}

/// A [`CatalogSource`](crate::traits::CatalogSource) backed by a directory.
#[derive(Debug, Clone)]
pub struct DirCatalog {
    pub dir: PathBuf,
}

impl crate::traits::CatalogSource for DirCatalog {
    fn apps(&self) -> Result<Vec<App>> {
        load_dir(&self.dir)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    const FULL_ENTRY: &str = r#"
        id = "slack"
        name = "Slack"
        bundle_id = "com.tinyspeck.slackmacgap"
        install_path = "/Applications/Slack.app"
        installer_type = "pkg"
        expected_team_id = "BQR82RBBHL"
        blocking_processes = ["Slack"]
        min_os = "15.0"

        [download_url]
        universal = "https://example.com/slack.pkg"

        [version_source]
        type = "vendor_json"
        url = "https://example.com/releases.json"
        json_pointer = "/current/version"
    "#;

    fn temp_dir(name: &str) -> PathBuf {
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!(
            "hammer-control-catalog-{name}-{}-{stamp}",
            std::process::id()
        ))
    }

    #[test]
    fn parses_a_full_entry() {
        let app: App = toml::from_str(FULL_ENTRY).unwrap();
        assert_eq!(app.id, "slack");
        assert_eq!(app.bundle_id, "com.tinyspeck.slackmacgap");
        assert_eq!(app.installer_type, InstallerType::Pkg);
        assert_eq!(app.install_mode, InstallMode::Install);
        assert_eq!(app.expected_team_id, "BQR82RBBHL");
        assert_eq!(app.blocking_processes, ["Slack"]);
        assert_eq!(app.min_os.as_deref(), Some("15.0"));
        assert_eq!(
            app.download_url.for_arch("arm64"),
            Some("https://example.com/slack.pkg")
        );
        assert_eq!(
            app.version_source,
            Some(VersionSource::VendorJson {
                url: "https://example.com/releases.json".into(),
                json_pointer: "/current/version".into(),
                method: None,
                body: None,
                leading_version: false,
                download_url_pointer: None,
                download_url_template: None,
                download_url_templates: None,
                download_url_pointers: None,
            })
        );
    }

    #[test]
    fn parses_update_only_install_mode() {
        let entry = FULL_ENTRY.replace(
            "min_os = \"15.0\"",
            "min_os = \"15.0\"\n        install_mode = \"update_only\"",
        );
        let app: App = toml::from_str(&entry).unwrap();
        assert_eq!(app.install_mode, InstallMode::UpdateOnly);
        assert_eq!(app.install_mode.as_str(), "update_only");
        let json = serde_json::to_value(&app).unwrap();
        assert_eq!(json["install_mode"], "update_only");
    }

    #[test]
    fn parses_a_managed_entry_without_installer_fields() {
        let app: App = toml::from_str(
            r#"
            id = "pages"
            name = "Pages"
            bundle_id = "com.apple.iWork.Pages"
            install_path = "/Applications/Pages.app"
            managed_by = "app_store"
            "#,
        )
        .unwrap();
        app.validate().unwrap();
        assert_eq!(app.managed_by, Some(ManagedBy::AppStore));
        assert!(app.version_source.is_none());
        assert!(app.download_url.is_empty());
        assert_eq!(app.installer_type, InstallerType::Pkg);
        assert!(app.expected_team_id.is_empty());
        assert_eq!(app.managed_by.unwrap().as_str(), "app_store");
    }

    #[test]
    fn rejects_an_unknown_manager() {
        let entry = FULL_ENTRY.replace(
            "min_os = \"15.0\"",
            "min_os = \"15.0\"\n        managed_by = \"brew\"",
        );
        assert!(toml::from_str::<App>(&entry).is_err());
    }

    #[test]
    fn rejects_an_unknown_install_mode() {
        let entry = FULL_ENTRY.replace(
            "min_os = \"15.0\"",
            "min_os = \"15.0\"\n        install_mode = \"sometimes\"",
        );
        assert!(toml::from_str::<App>(&entry).is_err());
    }

    #[test]
    fn parses_python_and_node_version_keys() {
        assert_eq!(
            InstalledVersionKey::parse("node"),
            Some(InstalledVersionKey::Node)
        );
        assert_eq!(
            InstalledVersionKey::parse("python"),
            Some(InstalledVersionKey::Python)
        );
        assert_eq!(InstalledVersionKey::Node.as_str(), "node");
        assert_eq!(
            InstalledVersionKey::parse("java"),
            Some(InstalledVersionKey::Java)
        );
        assert_eq!(
            InstalledVersionKey::parse("java8"),
            Some(InstalledVersionKey::Java8)
        );
        assert_eq!(
            InstalledVersionKey::parse("command"),
            Some(InstalledVersionKey::Command)
        );
    }

    #[test]
    fn every_protocol_version_key_round_trips() {
        for key in hammer_control_protocol::helper::SUPPORTED_INSTALLED_VERSION_KEYS {
            let parsed = InstalledVersionKey::parse(key).unwrap();
            assert_eq!(parsed.as_str(), *key);
        }
    }

    #[test]
    fn parses_a_build_version_entry() {
        let app: App = toml::from_str(
            r#"
            id = "brave"
            name = "Brave Browser"
            bundle_id = "com.brave.Browser"
            install_path = "/Applications/Brave Browser.app"
            installer_type = "dmg"
            expected_team_id = "KL8N8XSYF4"
            installed_version_key = "bundle"

            [download_url]
            universal = "https://example.com/Brave-Browser.dmg"

            [version_source]
            type = "sparkle_feed"
            url = "https://example.com/appcast.xml"
            prefer_build_version = true
            "#,
        )
        .unwrap();

        assert_eq!(app.installed_version_key, InstalledVersionKey::Bundle);
        assert_eq!(
            app.version_source,
            Some(VersionSource::SparkleFeed {
                url: "https://example.com/appcast.xml".into(),
                prefer_build_version: true,
                use_enclosure_url: false,
            })
        );
    }

    #[test]
    fn rejects_a_sparkle_version_key_mismatch() {
        let app: App = toml::from_str(
            r#"
            id = "mismatch"
            name = "Mismatch"
            bundle_id = "com.example.mismatch"
            install_path = "/Applications/Mismatch.app"
            installer_type = "dmg"
            expected_team_id = "BQR82RBBHL"
            installed_version_key = "short"

            [download_url]
            universal = "https://example.com/Mismatch.dmg"

            [version_source]
            type = "sparkle_feed"
            url = "https://example.com/appcast.xml"
            prefer_build_version = true
            "#,
        )
        .unwrap();
        assert!(app.validate().is_err());
    }

    #[test]
    fn parses_per_architecture_hashes_from_toml() {
        let hash = |byte: char| byte.to_string().repeat(64);
        let entry = FULL_ENTRY.replace(
            "min_os = \"15.0\"",
            "min_os = \"15.0\"\n        sha256_arm64 = \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n        sha256_x86_64 = \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n        sha256_universal = \"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\"",
        );
        let app: App = toml::from_str(&entry).unwrap();
        assert_eq!(app.sha256_for_arch("aarch64"), Some(hash('a').as_str()));
        assert_eq!(app.sha256_for_arch("x86_64"), Some(hash('b').as_str()));
        assert_eq!(app.sha256_for_arch("universal"), Some(hash('c').as_str()));
    }

    #[test]
    fn parses_logo_fields() {
        let entry = FULL_ENTRY.replace(
            "min_os = \"15.0\"",
            "min_os = \"15.0\"\n        logo_url = \"https://example.com/logo.png\"\n        logo_sha256 = \"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\"",
        );
        let app: App = toml::from_str(&entry).unwrap();
        app.validate().unwrap();
        assert_eq!(
            app.logo_url.as_deref(),
            Some("https://example.com/logo.png")
        );
        assert_eq!(
            app.logo_sha256.as_deref(),
            Some("cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc")
        );
    }

    #[test]
    fn rejects_an_insecure_logo_url() {
        let entry = FULL_ENTRY.replace(
            "min_os = \"15.0\"",
            "min_os = \"15.0\"\n        logo_url = \"http://example.com/logo.png\"",
        );
        let app: App = toml::from_str(&entry).unwrap();
        assert!(app.validate().is_err());
    }

    #[test]
    fn rejects_an_invalid_logo_hash() {
        let entry = FULL_ENTRY.replace(
            "min_os = \"15.0\"",
            "min_os = \"15.0\"\n        logo_sha256 = \"not-a-hash\"",
        );
        let app: App = toml::from_str(&entry).unwrap();
        assert!(app.validate().is_err());
    }

    #[test]
    fn selects_hashes_per_architecture() {
        let hash = |byte: char| byte.to_string().repeat(64);

        let app = App {
            sha256: Some(hash('a')),
            sha256_universal: Some(hash('b')),
            sha256_arm64: Some(hash('c')),
            sha256_x86_64: Some(hash('d')),
            ..App::default()
        };

        assert_eq!(app.sha256_for_arch("arm64"), Some(hash('c').as_str()));
        assert_eq!(app.sha256_for_arch("aarch64"), Some(hash('c').as_str()));
        assert_eq!(app.sha256_for_arch("x86_64"), Some(hash('d').as_str()));
        assert_eq!(app.sha256_for_arch("x64"), Some(hash('d').as_str()));
        assert_eq!(app.sha256_for_arch("universal"), Some(hash('b').as_str()));
        assert!(app.has_pinned_digest());
    }

    #[test]
    fn falls_back_from_universal_and_legacy_hashes() {
        let hash = |byte: char| byte.to_string().repeat(64);

        let legacy = App {
            sha256: Some(hash('a')),
            ..App::default()
        };
        assert_eq!(legacy.sha256_for_arch("arm64"), Some(hash('a').as_str()));

        let universal = App {
            sha256: Some(hash('a')),
            sha256_universal: Some(hash('b')),
            ..App::default()
        };
        assert_eq!(universal.sha256_for_arch("arm64"), Some(hash('b').as_str()));
        assert_eq!(
            universal.sha256_for_arch("x86_64"),
            Some(hash('b').as_str())
        );
    }

    #[test]
    fn validates_hashes_and_dates() {
        let hash = |byte: char| byte.to_string().repeat(64);

        let mut app: App = toml::from_str(FULL_ENTRY).unwrap();
        app.sha256_arm64 = Some(hash('c'));
        app.sha256_x86_64 = Some(hash('d'));
        app.sha256_universal = Some(hash('e'));
        app.published_at = Some("2026-12-13".into());
        app.last_verified_at = Some("2026-12-13".into());
        app.eol_date = Some("2030-01-01".into());
        app.validate().unwrap();

        app.sha256_arm64 = Some("not-a-hash".into());
        assert!(app.validate().is_err());
        app.sha256_arm64 = None;

        app.published_at = Some("2026-13-01".into());
        assert!(app.validate().is_err());
        app.published_at = None;

        app.last_verified_at = Some("13-12-2026".into());
        assert!(app.validate().is_err());
    }

    #[test]
    fn applies_defaults_and_renames_installer_types() {
        let app: App = toml::from_str(
            r#"
            id = "arc"
            name = "Arc"
            bundle_id = "company.thebrowser.Browser"
            install_path = "/Applications/Arc.app"
            installer_type = "pkg_in_dmg"
            expected_team_id = "S6N382Y83G"

            [download_url]
            arm64 = "https://example.com/arc-arm64.dmg"

            [version_source]
            type = "redirect_header"
            url = "https://example.com/arc/latest"
            "#,
        )
        .unwrap();

        assert_eq!(app.installer_type, InstallerType::PkgInDmg);
        assert!(app.sha256.is_none());
        assert!(app.blocking_processes.is_empty());
        assert!(app.min_os.is_none());
        assert_eq!(app.download_url.for_arch("x86_64"), None);
        assert_eq!(
            app.version_source,
            Some(VersionSource::RedirectHeader {
                url: "https://example.com/arc/latest".into(),
                header: "location".into(),
            })
        );
    }

    #[test]
    fn parses_and_validates_regex_version_sources() {
        let mut app: App = toml::from_str(FULL_ENTRY).unwrap();
        app.version_source = Some(VersionSource::Regex {
            url: "https://example.com/changelog".into(),
            pattern: r"Version ([0-9.]+)".into(),
            group: 1,
            download_url_template: None,
            download_url_templates: None,
        });
        app.validate().unwrap();

        app.version_source = Some(VersionSource::Regex {
            url: "https://example.com/changelog".into(),
            pattern: "(unclosed".into(),
            group: 1,
            download_url_template: None,
            download_url_templates: None,
        });
        assert!(app.validate().is_err());

        app.version_source = Some(VersionSource::Regex {
            url: "https://example.com/changelog".into(),
            pattern: r"Version ([0-9.]+)".into(),
            group: 2,
            download_url_template: None,
            download_url_templates: None,
        });
        assert!(app.validate().is_err());

        app.version_source = Some(VersionSource::Regex {
            url: "https://example.com/changelog".into(),
            pattern: r"Version ([0-9.]+)".into(),
            group: 1,
            download_url_template: Some("https://example.com/App-{version}.dmg".into()),
            download_url_templates: None,
        });
        app.validate().unwrap();

        app.version_source = Some(VersionSource::Regex {
            url: "https://example.com/changelog".into(),
            pattern: r"Version ([0-9.]+)".into(),
            group: 1,
            download_url_template: Some("http://example.com/App-{version}.dmg".into()),
            download_url_templates: None,
        });
        assert!(app.validate().is_err());

        app.version_source = Some(VersionSource::Regex {
            url: "https://example.com/changelog".into(),
            pattern: r"Version ([0-9.]+)".into(),
            group: 1,
            download_url_template: None,
            download_url_templates: Some(BTreeMap::from([(
                "ppc".into(),
                "https://example.com/App-{version}.dmg".into(),
            )])),
        });
        assert!(app.validate().is_err());
    }

    #[test]
    fn parses_download_headers_and_rejects_invalid_values() {
        let mut text = FULL_ENTRY.to_string();
        text.push_str("\n[download_headers]\nReferer = \"https://example.com/download.html\"\n");
        let app: App = toml::from_str(&text).unwrap();
        assert_eq!(
            app.download_headers.get("Referer").map(String::as_str),
            Some("https://example.com/download.html")
        );
        app.validate().unwrap();

        let mut bad_name = app.clone();
        bad_name
            .download_headers
            .insert("Bad Name".into(), "value".into());
        assert!(bad_name.validate().is_err());

        let mut bad_value = app;
        bad_value
            .download_headers
            .insert("Referer".into(), "value\r\nInjected".into());
        assert!(bad_value.validate().is_err());
    }

    #[test]
    fn rejects_a_relative_install_path() {
        let mut app: App = toml::from_str(FULL_ENTRY).unwrap();
        app.install_path = "Applications/Slack.app".into();
        assert!(app.validate().is_err());
    }

    #[test]
    fn rejects_a_parent_dir_install_path() {
        let mut app: App = toml::from_str(FULL_ENTRY).unwrap();
        app.install_path = "/Applications/../Evil.app".into();
        assert!(app.validate().is_err());
    }

    #[test]
    fn user_mode_install_path_fails_closed_without_home() {
        let app: App = toml::from_str(FULL_ENTRY).unwrap();
        assert!(app.install_path_with_home(true, None).is_err());

        let home = PathBuf::from("/Users/example");
        assert_eq!(
            app.install_path_with_home(true, Some(home.clone()))
                .unwrap(),
            home.join("Applications/Slack.app")
        );
        assert_eq!(
            app.install_path_with_home(false, None).unwrap(),
            PathBuf::from("/Applications/Slack.app")
        );
    }

    #[test]
    fn user_mode_rejects_a_non_applications_path() {
        let mut app: App = toml::from_str(FULL_ENTRY).unwrap();
        app.install_path = "/Library/Slack.app".into();
        assert!(app
            .install_path_with_home(true, Some(PathBuf::from("/Users/example")))
            .is_err());
    }

    #[test]
    fn rejects_a_bad_sha256() {
        let mut app: App = toml::from_str(FULL_ENTRY).unwrap();
        app.sha256 = Some("not-a-hash".into());
        assert!(app.validate().is_err());
    }

    #[test]
    fn loads_and_sorts_a_directory() {
        let dir = temp_dir("sort");
        fs::create_dir_all(&dir).unwrap();
        fs::write(
            dir.join("b.toml"),
            FULL_ENTRY.replace("id = \"slack\"", "id = \"b\""),
        )
        .unwrap();
        fs::write(
            dir.join("a.toml"),
            FULL_ENTRY.replace("id = \"slack\"", "id = \"a\""),
        )
        .unwrap();
        fs::write(dir.join("README.md"), "ignored").unwrap();

        let apps = load_dir(&dir).unwrap();
        assert_eq!(
            apps.iter().map(|app| app.id.as_str()).collect::<Vec<_>>(),
            ["a", "b"]
        );

        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn rejects_duplicate_ids() {
        let dir = temp_dir("duplicate");
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("one.toml"), FULL_ENTRY).unwrap();
        fs::write(dir.join("two.toml"), FULL_ENTRY).unwrap();

        let error = load_dir(&dir).unwrap_err().to_string();
        assert!(error.contains("duplicate app id"));

        fs::remove_dir_all(&dir).unwrap();
    }
    #[test]
    fn parses_leading_version_and_command_probe() {
        let entry = r#"
id = "aws-cli"
name = "AWS CLI"
bundle_id = "com.amazon.aws.cli2"
install_path = "/usr/local"
installer_type = "pkg"
expected_team_id = "94KV3E626L"
installed_version_key = "command"
version_command = ["/usr/local/bin/aws", "--version"]

[download_url]
universal = "https://example.com/aws.pkg"

[version_source]
type = "vendor_json"
url = "https://example.com/version.json"
json_pointer = "/version"
leading_version = true
"#;
        let app: App = toml::from_str(entry).unwrap();
        assert_eq!(app.installed_version_key, InstalledVersionKey::Command);
        assert_eq!(
            app.version_command.as_deref(),
            Some(&["/usr/local/bin/aws".to_string(), "--version".to_string()][..])
        );
        assert!(matches!(
            app.version_source,
            Some(VersionSource::VendorJson {
                leading_version: true,
                ..
            })
        ));
    }

    #[test]
    fn command_probe_requires_a_command() {
        let entry = r#"
id = "aws-cli"
name = "AWS CLI"
bundle_id = "com.amazon.aws.cli2"
install_path = "/usr/local"
installer_type = "pkg"
expected_team_id = "94KV3E626L"
installed_version_key = "command"

[download_url]
universal = "https://example.com/aws.pkg"

[version_source]
type = "fixed_url"
url = "https://example.com/aws.pkg"
"#;
        let app: App = toml::from_str(entry).unwrap();
        assert!(app.validate().is_err());
    }
}
