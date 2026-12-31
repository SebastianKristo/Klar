use std::{
    collections::hash_map::DefaultHasher,
    ffi::{c_char, CStr, OsStr},
    fs,
    hash::{Hash, Hasher},
    os::unix::{ffi::OsStrExt, fs::MetadataExt},
    path::Path,
};

fn markers(name: &str) -> Option<&'static [&'static str]> {
    Some(match name {
        "node_modules" => &[
            "package-lock.json",
            "yarn.lock",
            "pnpm-lock.yaml",
            "bun.lock",
            "bun.lockb",
        ],
        ".next" | ".nuxt" | ".svelte-kit" | ".parcel-cache" | ".turbo" => &["package.json"],
        ".build" => &["Package.swift"],
        "target" => &["Cargo.toml", "pom.xml"],
        ".gradle" => &["settings.gradle", "settings.gradle.kts"],
        "build" => &["build.gradle", "build.gradle.kts"],
        ".pytest_cache" => &["pyproject.toml", "pytest.ini", "setup.cfg"],
        ".mypy_cache" => &["pyproject.toml", "mypy.ini"],
        ".ruff_cache" => &["pyproject.toml", "ruff.toml", ".ruff.toml"],
        _ => return None,
    })
}
#[no_mangle]
pub unsafe extern "C" fn klar_candidate(name: *const c_char) -> bool {
    !name.is_null()
        && CStr::from_ptr(name)
            .to_str()
            .ok()
            .and_then(markers)
            .is_some()
}
#[repr(C)]
#[derive(Default)]
pub struct Project {
    size: i64,
    newest: i64,
    stamp: u64,
    marker: [u8; 32],
}

// Include hidden children. Refuse incomplete trees and nested repositories.
// The stamp detects ordinary edits between review and move, independent of directory order.
fn inspect(root: &Path, stop: extern "C" fn() -> bool) -> Option<Project> {
    let names = markers(root.file_name()?.to_str()?)?;
    let base = root.parent()?;
    let marker = names
        .iter()
        .find(|n| fs::symlink_metadata(base.join(n)).is_ok_and(|m| m.is_file()))?;
    let mut result = Project::default();
    result.marker[..marker.len()].copy_from_slice(marker.as_bytes());
    let mut todo = vec![root.to_owned()];
    let device = fs::symlink_metadata(root).ok()?.dev();
    while let Some(p) = todo.pop() {
        if stop() || matches!(p.file_name()?.as_bytes(), b".git" | b".hg" | b".svn") {
            return None;
        }
        let m = fs::symlink_metadata(&p).ok()?;
        if m.dev() != device || (p == root && !m.is_dir()) {
            return None;
        }
        let mut h = DefaultHasher::new();
        (&p, m.ino(), m.ctime(), m.ctime_nsec(), m.len(), marker).hash(&mut h);
        result.stamp ^= h.finish();
        result.newest = result.newest.max(m.mtime());
        if m.is_dir() {
            for child in fs::read_dir(p).ok()? {
                if stop() {
                    return None;
                }
                todo.push(child.ok()?.path());
            }
        } else if m.is_file() {
            result.size = result.size.checked_add(i64::try_from(m.len()).ok()?)?;
        } else if !m.is_symlink() {
            return None;
        }
    }
    Some(result)
}
#[no_mangle]
pub unsafe extern "C" fn klar_project(
    path: *const c_char,
    out: *mut Project,
    stop: extern "C" fn() -> bool,
) -> bool {
    if path.is_null() || out.is_null() {
        return false;
    }
    let root = Path::new(OsStr::from_bytes(CStr::from_ptr(path).to_bytes()));
    if let Some(v) = inspect(root, stop) {
        out.write(v);
        true
    } else {
        false
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    extern "C" fn cancel() -> bool {
        true
    }
    extern "C" fn run() -> bool {
        false
    }
    #[test]
    fn project_tree() {
        let base = std::env::temp_dir().join(format!(
            "klar-test-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let root = base.join(".ruff_cache");
        fs::create_dir(&base).unwrap();
        fs::create_dir(&root).unwrap();
        let marker = base.join("ruff.toml");
        std::os::unix::fs::symlink(&root, &marker).unwrap();
        assert!(inspect(&root, run).is_none());
        fs::remove_file(&marker).unwrap();
        fs::write(&marker, "ok").unwrap();
        fs::write(root.join(".hidden"), "test").unwrap();
        std::os::unix::fs::symlink(&base, root.join("link")).unwrap();
        assert!(inspect(&root, cancel).is_none());
        assert_eq!(inspect(&root, run).unwrap().size, 4);
        fs::create_dir(root.join(".git")).unwrap();
        assert!(inspect(&root, run).is_none());
        fs::remove_dir_all(base).unwrap();
    }
}
