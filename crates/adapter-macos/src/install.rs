//! Best-effort install source and duplicate bundle detection.

use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};

use hammer_control_core::{App, ManagedBy};

/// What we found for one catalog app on this Mac.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InstallInspection {
    pub source: &'static str,
    pub duplicates: Vec<String>,
}

/// Index installed `.app` bundles by bundle identifier.
///
/// This scans the standard application folders once so a full status report
/// can inspect every catalog app without rescanning the disk per app.
pub fn app_bundle_index() -> HashMap<String, Vec<PathBuf>> {
    let mut roots = vec![
        PathBuf::from("/Applications"),
        PathBuf::from("/System/Applications"),
    ];

    if let Some(home) = std::env::var_os("HOME") {
        roots.push(PathBuf::from(home).join("Applications"));
    }

    let mut index: HashMap<String, Vec<PathBuf>> = HashMap::new();

    for root in roots {
        collect_bundles(&root, 0, &mut index);
    }

    for paths in index.values_mut() {
        paths.sort();
        paths.dedup();
    }

    index
}

/// Inspect one catalog app using a bundle index built by [`app_bundle_index`].
pub fn inspect_install(
    app: &App,
    user_mode: bool,
    index: &HashMap<String, Vec<PathBuf>>,
) -> InstallInspection {
    let paths = index.get(&app.bundle_id).cloned().unwrap_or_default();
    let expected = app.install_path(user_mode).ok();
    let primary = expected
        .filter(|path| path.exists())
        .or_else(|| paths.first().cloned());

    let duplicates = if paths.len() > 1 {
        paths
            .iter()
            .map(|path| path.to_string_lossy().to_string())
            .collect()
    } else {
        Vec::new()
    };

    let source = primary
        .as_deref()
        .map(|path| classify_install(app, path))
        .unwrap_or("unknown");

    InstallInspection { source, duplicates }
}

fn classify_install(app: &App, path: &Path) -> &'static str {
    if app.managed_by == Some(ManagedBy::AppStore)
        || path.starts_with("/System/Applications")
        || path.join("Contents/_MASReceipt/receipt").exists()
    {
        return "app_store";
    }

    if app.managed_by == Some(ManagedBy::CreativeCloud)
        || app.self_updating
        || path.join("Contents/Frameworks/Sparkle.framework").exists()
    {
        return "vendor_updater";
    }

    if matches!(
        app.managed_by,
        Some(ManagedBy::Mdm) | Some(ManagedBy::Softwareupdate)
    ) {
        return "mdm";
    }

    match fs::metadata(path) {
        Ok(metadata) => {
            #[cfg(unix)]
            {
                use std::os::unix::fs::MetadataExt;
                if metadata.uid() == 0 && metadata.gid() == 0 {
                    return "mdm";
                }
            }
            let _ = metadata;
            "manual"
        }
        Err(_) => "unknown",
    }
}

fn collect_bundles(dir: &Path, depth: usize, index: &mut HashMap<String, Vec<PathBuf>>) {
    if depth > 2 {
        return;
    }

    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };

    for entry in entries.flatten() {
        let path = entry.path();

        if path.extension().and_then(|extension| extension.to_str()) == Some("app") {
            if let Some(bundle_id) = bundle_id(&path) {
                index.entry(bundle_id).or_default().push(path);
            }
        } else if path.is_dir() && depth < 2 {
            collect_bundles(&path, depth + 1, index);
        }
    }
}

fn bundle_id(path: &Path) -> Option<String> {
    let info = path.join("Contents/Info.plist");
    let value = plist::Value::from_file(&info).ok()?;
    let dict = value.as_dictionary()?;
    let id = dict.get("CFBundleIdentifier")?.as_string()?.trim();

    (!id.is_empty()).then(|| id.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn classifies_by_app_store_receipt_and_sparkle() {
        let dir =
            std::env::temp_dir().join(format!("hammer-install-source-{}", std::process::id()));
        let app_store = dir.join("Store.app");
        fs::create_dir_all(app_store.join("Contents/_MASReceipt")).unwrap();
        fs::write(app_store.join("Contents/_MASReceipt/receipt"), b"receipt").unwrap();

        let sparkle = dir.join("Vendor.app");
        fs::create_dir_all(sparkle.join("Contents/Frameworks/Sparkle.framework")).unwrap();

        let mut app = App::default();
        app.managed_by = None;
        app.self_updating = false;

        assert_eq!(classify_install(&app, &app_store), "app_store");
        assert_eq!(classify_install(&app, &sparkle), "vendor_updater");

        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn index_groups_duplicate_bundles() {
        let dir =
            std::env::temp_dir().join(format!("hammer-duplicate-bundles-{}", std::process::id()));
        let one = dir.join("Applications/One/Chat.app/Contents");
        let two = dir.join("Applications/Two/Chat.app/Contents");
        fs::create_dir_all(&one).unwrap();
        fs::create_dir_all(&two).unwrap();
        let plist = r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.example.chat</string></dict></plist>"#;
        fs::write(one.join("Info.plist"), plist).unwrap();
        fs::write(two.join("Info.plist"), plist).unwrap();

        let mut index = HashMap::new();
        collect_bundles(&dir.join("Applications"), 0, &mut index);

        assert_eq!(
            index.get("com.example.chat").map(|paths| paths.len()),
            Some(2)
        );

        let _ = fs::remove_dir_all(dir);
    }
}
