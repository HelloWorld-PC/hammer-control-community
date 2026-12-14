use std::path::PathBuf;

use hammer_control_core::catalog::{load_dir, InstallerType};
use hammer_control_core::manifest::{read_signed_manifest, read_verifying_key, Manifest};
use hammer_control_core::App;

fn catalog_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../catalog")
}

fn is_team_id(value: &str) -> bool {
    value.len() == 10
        && value
            .chars()
            .all(|character| character.is_ascii_alphanumeric())
}

fn entry<'a>(apps: &'a [App], id: &str) -> &'a App {
    apps.iter()
        .find(|app| app.id == id)
        .unwrap_or_else(|| panic!("missing catalog entry {id}"))
}

#[test]
fn all_poc_entries_are_valid_and_signed() {
    let dir = catalog_dir();
    let apps = load_dir(&dir).unwrap();

    assert!(apps.len() >= 128, "catalog shrank below the core set");

    let expected = [
        ("1password", "2BUA8C4S2C", InstallerType::Pkg),
        (
            "adobe-acrobat-reader",
            "JQ525L2MZD",
            InstallerType::PkgInDmg,
        ),
        ("alfred", "XZZXE9SED4", InstallerType::Dmg),
        ("alt-tab", "QXD7GW8FHY", InstallerType::Zip),
        ("android-studio", "EQHXZ8M8AV", InstallerType::Dmg),
        ("antigravity", "EQHXZ8M8AV", InstallerType::Dmg),
        ("anydesk", "KHRWM533LU", InstallerType::Dmg),
        ("appcleaner", "X85ZX835W9", InstallerType::Zip),
        ("arc", "S6N382Y83G", InstallerType::Zip),
        ("audacity", "6EPAF2X3PR", InstallerType::Dmg),
        ("aws-cli", "94KV3E626L", InstallerType::Pkg),
        ("betterdisplay", "299YSU96J7", InstallerType::Dmg),
        ("bitwarden", "LTZ2PFU5D6", InstallerType::Dmg),
        ("blender", "68UA947AUU", InstallerType::Dmg),
        ("brave", "KL8N8XSYF4", InstallerType::Dmg),
        ("browserosaurus", "Z89KPMLTFR", InstallerType::Zip),
        ("bruno", "W7LPPWA48L", InstallerType::Dmg),
        ("caffeine", "YD6LEYT6WZ", InstallerType::Dmg),
        ("calibre", "NTY7FVCEKP", InstallerType::Dmg),
        ("chatgpt", "2DC432GLL2", InstallerType::Zip),
        ("chrome", "EQHXZ8M8AV", InstallerType::Dmg),
        ("citrix-workspace", "S272Y5R93J", InstallerType::Pkg),
        ("claude", "Q6L2SF6YDW", InstallerType::Zip),
        ("cleanshot-x", "AFJU4P8ZV4", InstallerType::Dmg),
        ("coconutbattery", "R5SC3K86L5", InstallerType::Zip),
        ("cursor", "VDXQ22DGB9", InstallerType::Dmg),
        ("cyberduck", "G69SCX94XU", InstallerType::Zip),
        ("db-browser-for-sqlite", "C34AV33YLK", InstallerType::Dmg),
        ("dbeaver", "42B6MDKMW8", InstallerType::Dmg),
        ("dbvisualizer", "U9TP5KYV49", InstallerType::Dmg),
        ("discord", "53Q6R32WPB", InstallerType::Dmg),
        ("displaylink", "73YQY62QM3", InstallerType::Pkg),
        ("docker-desktop", "9BNSXJN65R", InstallerType::Dmg),
        ("draw.io", "UZEUFB4N53", InstallerType::Dmg),
        ("duo-desktop", "FNN8Z5JMFP", InstallerType::Pkg),
        ("eclipse", "JCDTMS22B4", InstallerType::Dmg),
        ("figma", "T8RA8NE3B7", InstallerType::Zip),
        ("firefox", "43AQ936H96", InstallerType::Pkg),
        ("ghostty", "24VZTF6M5V", InstallerType::Dmg),
        ("gimp", "T25BQ8HSJF", InstallerType::Dmg),
        ("godot", "6K46PWY5DM", InstallerType::Zip),
        ("google-drive", "EQHXZ8M8AV", InstallerType::PkgInDmg),
        ("google-gemini", "EQHXZ8M8AV", InstallerType::Dmg),
        ("gpg-suite", "PKV8ZPD836", InstallerType::PkgInDmg),
        ("grammarly-desktop", "W8F64X92K3", InstallerType::Dmg),
        ("grok-bot", "DCNK4UB866", InstallerType::Dmg),
        ("hammerspoon", "VQCYSNZB89", InstallerType::Zip),
        ("handy", "UWFLB4GC25", InstallerType::Dmg),
        ("hiddenbar", "W777S7V8TN", InstallerType::Zip),
        ("ice", "K2ATHQPJDP", InstallerType::Zip),
        ("iina", "67CQ77V27R", InstallerType::Dmg),
        ("inkscape", "SW3D6BB6A6", InstallerType::Dmg),
        ("intellij-idea", "2ZEFAR8TH3", InstallerType::Dmg),
        ("iterm2", "H7V7XYVQ7D", InstallerType::Zip),
        ("java-21", "JCDTMS22B4", InstallerType::Pkg),
        ("java-25", "JCDTMS22B4", InstallerType::Pkg),
        ("java-8", "JCDTMS22B4", InstallerType::Pkg),
        ("jetbrains-toolbox", "2ZEFAR8TH3", InstallerType::Dmg),
        ("keepassxc", "G2S7P7J672", InstallerType::Dmg),
        ("keka", "4FG648TM2A", InstallerType::Dmg),
        ("libreoffice", "7P5S3ZLCN7", InstallerType::Dmg),
        ("linearmouse", "C5686NKYJ7", InstallerType::Dmg),
        ("lm-studio", "D65G88RHWN", InstallerType::Dmg),
        ("lulu", "VBG97UB4TA", InstallerType::Dmg),
        ("maccy", "MN3X4648SC", InstallerType::Zip),
        ("microsoft-edge", "UBF8T346G9", InstallerType::Dmg),
        ("microsoft-teams", "UBF8T346G9", InstallerType::Pkg),
        ("mongodb-compass", "4XWMY46275", InstallerType::Dmg),
        ("monitorcontrol", "299YSU96J7", InstallerType::Dmg),
        ("node-lts", "HX7739G8FX", InstallerType::Pkg),
        ("notion", "LBQJ96FQ8D", InstallerType::Dmg),
        ("nudge", "T4SK8ZXCXG", InstallerType::Pkg),
        ("obs", "2MMRE5MTB8", InstallerType::Dmg),
        ("obsidian", "6JSW4SJWN9", InstallerType::Dmg),
        ("ollama", "3MU9H2V9Y9", InstallerType::Zip),
        ("onedrive", "UBF8T346G9", InstallerType::Pkg),
        ("opencode", "5NZ4Q7NXJ4", InstallerType::Dmg),
        ("orbstack", "HUAQ24HBR6", InstallerType::Dmg),
        ("pgadmin4", "TCHGL2R7C5", InstallerType::Dmg),
        ("podman-desktop", "HYSCB8KRL2", InstallerType::Dmg),
        ("postman", "H7H8Q7M5CK", InstallerType::Zip),
        ("privileges", "7R5ZEU67FQ", InstallerType::Pkg),
        ("protonvpn", "J6S6Q257EK", InstallerType::Dmg),
        ("pycharm", "2ZEFAR8TH3", InstallerType::Dmg),
        ("python-3.14", "BMM5U3QVKW", InstallerType::Pkg),
        ("python-3.15", "BMM5U3QVKW", InstallerType::Pkg),
        ("rancher", "2Q6FHJR3H3", InstallerType::Dmg),
        ("raycast", "SY64MV22J9", InstallerType::Dmg),
        ("rectangle", "XSYZ3E4B7D", InstallerType::Dmg),
        ("rustdesk", "HZF9JMC8YN", InstallerType::Dmg),
        ("scenebuilder", "S7ZR395D8U", InstallerType::Dmg),
        ("sequel-ace", "NKQ4HJ66PX", InstallerType::Zip),
        ("shottr", "2Y683PRQWN", InstallerType::Dmg),
        ("signal", "U68MSDN6DR", InstallerType::Zip),
        ("slack", "BQR82RBBHL", InstallerType::Pkg),
        ("sourcetree", "UPXU4CQZ5P", InstallerType::Zip),
        ("spotify", "2FNC3A47ZF", InstallerType::Dmg),
        ("stats", "RP2S87B72W", InstallerType::Dmg),
        ("sublime-text", "Z6D26JE4Y4", InstallerType::Zip),
        ("swiftdialog", "PWA5E9TQ59", InstallerType::Pkg),
        ("tableau", "QJ4XPRK37C", InstallerType::PkgInDmg),
        ("tableplus", "3X57WP8E8V", InstallerType::Dmg),
        ("telegram", "6N38VWS5BX", InstallerType::Zip),
        ("thaw", "456BPWQ6U5", InstallerType::Zip),
        ("the-unarchiver", "S8EX82NJP6", InstallerType::Zip),
        ("thunderbird", "43AQ936H96", InstallerType::Dmg),
        ("tigervnc", "S5LX88A9BW", InstallerType::Dmg),
        ("tor-browser", "MADPSAYN6T", InstallerType::Dmg),
        ("typora", "9HWK5273G4", InstallerType::Dmg),
        ("unity-hub", "9QW8UQUTAA", InstallerType::Dmg),
        ("utm", "WDNLXAD4W8", InstallerType::Dmg),
        ("virtualbox", "VB5E2TV963", InstallerType::PkgInDmg),
        ("vlc", "75GAHG3SZQ", InstallerType::Dmg),
        ("vorssaint", "3D485NHW29", InstallerType::Dmg),
        ("vs-code", "UBF8T346G9", InstallerType::Zip),
        ("vscodium", "VC39D2VNQ7", InstallerType::Zip),
        ("warp", "2BBY89MBSN", InstallerType::Dmg),
        ("webex", "DE8Y96K9QP", InstallerType::Dmg),
        ("webstorm", "2ZEFAR8TH3", InstallerType::Dmg),
        ("wechat", "5A4RE8SF68", InstallerType::Dmg),
        ("whatsapp", "57T9237FN3", InstallerType::Zip),
        ("windows-app", "UBF8T346G9", InstallerType::Pkg),
        ("wireshark", "7Z6EMTD2C6", InstallerType::Dmg),
        ("xcodes-app", "ZU6GR6B2FY", InstallerType::Zip),
        ("xmind", "4WV38P2X5K", InstallerType::Dmg),
        ("xquartz", "NA574AWV7E", InstallerType::Pkg),
        ("zed", "MQ55VZLNZQ", InstallerType::Dmg),
        ("zoom", "BJ4HAAB9B3", InstallerType::Pkg),
    ];

    for (id, team_id, installer_type) in expected {
        let app = entry(&apps, id);
        assert_eq!(app.expected_team_id, team_id, "{id}");
        assert_eq!(app.installer_type, installer_type, "{id}");
        assert!(app.install_path.starts_with('/'), "{id}");
        assert!(
            app.download_url.arm64.is_some()
                || app.download_url.x86_64.is_some()
                || app.download_url.universal.is_some(),
            "{id} has no download URL"
        );
    }

    for app in &apps {
        let id = &app.id;
        assert!(!app.name.trim().is_empty(), "{id} has no name");
        assert!(app.bundle_id.contains('.'), "{id} bundle id");
        assert!(app.install_path.starts_with('/'), "{id} install path");
        if app.managed_by.is_none() {
            assert!(
                is_team_id(&app.expected_team_id),
                "{id} team id {:?}",
                app.expected_team_id
            );
            assert!(
                app.download_url.arm64.is_some()
                    || app.download_url.x86_64.is_some()
                    || app.download_url.universal.is_some(),
                "{id} has no download URL"
            );
        }
        let logo = app.logo_url.as_deref().expect("logo_url");
        assert!(logo.starts_with("https://"), "{id} logo url");
        assert!(
            app.logo_sha256
                .as_deref()
                .is_some_and(|hash| hash.len() == 64),
            "{id} logo hash"
        );
        assert!(app.last_verified_at.is_some(), "{id} verification date");
    }

    let signed = read_signed_manifest(&dir.join("catalog.json")).unwrap();
    let public_hex = std::fs::read_to_string(dir.join("catalog.pub")).unwrap();
    let key =
        hammer_control_core::pq::decode_hex(public_hex.trim()).expect("catalog public key");
    signed.verify_pq_any(&[key]).unwrap();
    assert_eq!(signed.manifest, Manifest::from_apps(apps));
}
