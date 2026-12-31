use std::{
    env, fs, io,
    io::Write,
    os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    path::Path,
    process::{Command, Stdio},
};
fn run(name: &str, args: &[&str]) -> i32 {
    for base in ["/opt/homebrew", "/usr/local"] {
        let bin = Path::new(base).join("bin").join(name);
        if !bin.is_file() {
            continue;
        }
        return Command::new(bin)
            .args(args)
            .env("CVD_CERTS_DIR", format!("{base}/etc/clamav/certs"))
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .ok()
            .and_then(|s| s.code())
            .unwrap_or(-1);
    }
    -1
}
fn summary(database: i32, scan: i32) -> String {
    let db = if database == 0 {
        "Database sjekket"
    } else {
        "Databaseoppdatering feilet"
    };
    let detail = match scan {
        0 => "Ingen rapporterte funn",
        1 => "Mulig funn. Kjør virussøk i Beskyttelse for detaljer.",
        _ => "Kontroll feilet. Sjekk tilgang til Nedlastinger.",
    };
    format!("{db} • {detail}")
}
fn write_report(dir: &Path, report: &str) -> io::Result<()> {
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(dir)?;
    if !dir.symlink_metadata()?.is_dir() {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    let tmp = dir.join(format!(".daily-{}", std::process::id()));
    let mut f = fs::OpenOptions::new()
        .create_new(true)
        .write(true)
        .mode(0o600)
        .open(&tmp)?;
    f.write_all(report.as_bytes())?;
    fs::rename(tmp, dir.join("schedule.txt"))
}
fn main() -> io::Result<()> {
    let home = env::var_os("HOME").ok_or(io::ErrorKind::NotFound)?;
    let dir = Path::new(&home).join("Library/Application Support/Klar");
    let downloads = Path::new(&home).join("Downloads");
    let db = run("freshclam", &[]);
    let scan = if downloads.symlink_metadata().is_ok_and(|m| m.is_dir()) {
        run(
            "clamscan",
            &[
                "--recursive",
                "--exclude-dir=[.]Klar-Karantene$",
                "--infected",
                "--follow-dir-symlinks=0",
                "--follow-file-symlinks=0",
                downloads.to_str().ok_or(io::ErrorKind::InvalidInput)?,
            ],
        )
    } else {
        -1
    };
    write_report(&dir, &summary(db, scan))
}
#[test]
fn statuses() {
    let dir = env::temp_dir().join(format!("klar-daily-{}", std::process::id()));
    fs::create_dir(&dir).unwrap();
    for (status, word) in [(0, "Ingen"), (1, "Mulig"), (2, "feilet")] {
        write_report(&dir, &summary(0, status)).unwrap();
        assert!(fs::read_to_string(dir.join("schedule.txt"))
            .unwrap()
            .contains(word));
    }
    fs::remove_dir_all(dir).unwrap();
}
