use std::path::{Path, PathBuf};

use clap::Subcommand;
use hammer_control_core::pq::{decode_hex, encode_hex};
use hammer_control_core::Result;

#[derive(Subcommand)]
pub enum PqCommand {
    /// Generate an ML-DSA-65 key pair
    Keygen {
        /// Directory for pq.key and pq.pub
        #[arg(long, default_value = "keys")]
        out: PathBuf,
    },
    /// Sign a file with ML-DSA-65
    Sign {
        /// Private key file
        #[arg(long)]
        key: PathBuf,
        /// File to sign
        #[arg(long)]
        file: PathBuf,
        /// Output signature path
        #[arg(long)]
        out: PathBuf,
    },
    /// Verify a file and signature with ML-DSA-65
    Verify {
        /// Public key file; defaults to the key embedded at build time
        #[arg(long)]
        key: Option<PathBuf>,
        /// File that was signed
        #[arg(long)]
        file: PathBuf,
        /// Signature file
        #[arg(long)]
        signature: PathBuf,
    },
}

pub fn run(command: PqCommand) -> Result<()> {
    match command {
        PqCommand::Keygen { out } => keygen(&out),
        PqCommand::Sign { key, file, out } => sign(&key, &file, &out),
        PqCommand::Verify {
            key,
            file,
            signature,
        } => verify(key.as_deref(), &file, &signature),
    }
}

fn keygen(out: &Path) -> Result<()> {
    let key_path = out.join("pq.key");
    let pub_path = out.join("pq.pub");

    if key_path.exists() || pub_path.exists() {
        return Err(format!("refusing to overwrite an existing key in {}", out.display()).into());
    }

    std::fs::create_dir_all(out).map_err(|e| format!("{}: {e}", out.display()))?;

    let (seed, public) = hammer_control_core::pq::generate_keypair();

    write_private(&key_path, &format!("{}\n", encode_hex(&seed)))?;
    std::fs::write(&pub_path, format!("{}\n", encode_hex(&public)))
        .map_err(|e| format!("{}: {e}", pub_path.display()))?;

    println!("wrote {}", key_path.display());
    println!("wrote {}", pub_path.display());
    Ok(())
}

fn sign(key: &Path, file: &Path, out: &Path) -> Result<()> {
    let seed = read_hex(key)?;
    let bytes = std::fs::read(file).map_err(|e| format!("{}: {e}", file.display()))?;
    let signature = hammer_control_core::pq::sign(&bytes, &seed)?;

    std::fs::write(out, format!("{}\n", encode_hex(&signature)))
        .map_err(|e| format!("{}: {e}", out.display()))?;
    println!("wrote {}", out.display());
    Ok(())
}

fn verify(key: Option<&Path>, file: &Path, signature: &Path) -> Result<()> {
    let keys = match key {
        Some(path) => vec![read_hex(path)?],
        None => hammer_control_core::manifest::embedded_pq_public_keys()?,
    };

    if keys.is_empty() {
        return Err(
            "no ML-DSA public key: pass --key or build with HAMMER_CONTROL_PQ_PUBKEY".into(),
        );
    }

    let bytes = std::fs::read(file).map_err(|e| format!("{}: {e}", file.display()))?;
    let signature = read_hex(signature)?;

    if !keys
        .iter()
        .any(|public| hammer_control_core::pq::verify(&bytes, &signature, public).is_ok())
    {
        return Err("signature does not match any trusted ML-DSA key".into());
    }

    println!("signature ok");
    Ok(())
}

fn read_hex(path: &Path) -> Result<Vec<u8>> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?;
    decode_hex(&text).map_err(|e| format!("{}: {e}", path.display()).into())
}

fn write_private(path: &Path, text: &str) -> Result<()> {
    std::fs::write(path, text).map_err(|e| format!("{}: {e}", path.display()))?;

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600))
            .map_err(|e| format!("{}: {e}", path.display()))?;
    }

    Ok(())
}
