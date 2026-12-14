fn main() {
    // `option_env!` in manifest.rs is evaluated at compile time. Rebuild when
    // the release key changes so a local signed-catalog test is not stale.
    println!("cargo:rerun-if-env-changed=HAMMER_CONTROL_CATALOG_PUBKEY");
}
