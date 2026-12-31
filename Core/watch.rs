// State per watched root. The initial snapshot is a baseline, not a scan.
use std::{
    collections::HashMap,
    ffi::{c_char, c_void, CStr, CString, OsStr},
    fs,
    os::unix::{ffi::OsStrExt, fs::MetadataExt},
    path::{Path, PathBuf},
};

#[derive(Clone, Copy, PartialEq, Eq)]
struct Stamp {
    inode: u64,
    length: u64,
    modified: (i64, i64),
    change: (i64, i64),
}
#[derive(Default)]
struct Root {
    known: HashMap<PathBuf, Stamp>,
    previous: HashMap<PathBuf, Stamp>,
    pending: HashMap<PathBuf, Stamp>,
    initialized: bool,
}
#[derive(Default)]
pub struct Watch {
    roots: HashMap<PathBuf, Root>,
}

fn snapshot(path: &Path) -> std::io::Result<HashMap<PathBuf, Stamp>> {
    let mut files = HashMap::new();
    if path.symlink_metadata()?.file_type().is_symlink() {
        return Err(std::io::ErrorKind::InvalidInput.into());
    }
    for e in fs::read_dir(path)? {
        let Ok(e) = e else { continue };
        if e.file_name().as_bytes().first() == Some(&b'.') {
            continue;
        }
        let p = e.path();
        let ext = p
            .extension()
            .and_then(OsStr::to_str)
            .unwrap_or("")
            .to_ascii_lowercase();
        if matches!(ext.as_str(), "part" | "crdownload" | "download" | "tmp") {
            continue;
        }
        let Ok(m) = e.metadata() else { continue };
        if m.is_file() {
            files.insert(
                p,
                Stamp {
                    inode: m.ino(),
                    length: m.len(),
                    modified: (m.mtime(), m.mtime_nsec()),
                    change: (m.ctime(), m.ctime_nsec()),
                },
            );
        }
    }
    Ok(files)
}
impl Root {
    fn poll(&mut self, path: &Path) -> std::io::Result<usize> {
        let now = snapshot(path)?;
        self.pending.clear();
        if self.initialized {
            self.known.retain(|p, _| now.contains_key(p));
            for (p, s) in &now {
                if self.previous.get(p) == Some(s) && self.known.get(p) != Some(s) {
                    self.pending.insert(p.clone(), *s);
                }
            }
        } else {
            self.known = now.clone();
            self.initialized = true;
        }
        self.previous = now;
        Ok(self.previous.len())
    }
}
#[no_mangle]
pub extern "C" fn klar_watch_new() -> *mut Watch {
    Box::into_raw(Box::default())
}
#[no_mangle]
pub unsafe extern "C" fn klar_watch_free(w: *mut Watch) {
    if !w.is_null() {
        drop(Box::from_raw(w))
    }
}
/// Single serial owner. The callback copies the path before returning.
#[no_mangle]
pub unsafe extern "C" fn klar_watch_poll(
    w: *mut Watch,
    dir: *const c_char,
    context: *mut c_void,
    visit: extern "C" fn(*mut c_void, *const c_char),
) -> i64 {
    if dir.is_null() || w.is_null() {
        return -1;
    }
    let path = Path::new(OsStr::from_bytes(CStr::from_ptr(dir).to_bytes()));
    let state = (*w).roots.entry(path.into()).or_default();
    let Ok(n) = state.poll(path) else { return -1 };
    for p in state.pending.keys() {
        if let Ok(name) = CString::new(p.as_os_str().as_bytes()) {
            visit(context, name.as_ptr())
        }
    }
    n as i64
}
#[no_mangle]
pub unsafe extern "C" fn klar_watch_ack(w: *mut Watch, file: *const c_char) {
    if file.is_null() || w.is_null() {
        return;
    }
    let p = Path::new(OsStr::from_bytes(CStr::from_ptr(file).to_bytes()));
    if let Some(root) = p.parent().and_then(|dir| (*w).roots.get_mut(dir)) {
        if let Some(stamp) = root.pending.remove(p) {
            root.known.insert(p.into(), stamp);
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn stable_changes_and_retries() {
        let path = std::env::temp_dir().join(format!("klar-watch-{}", std::process::id()));
        fs::create_dir(&path).unwrap();
        let file = path.join("førsøk");
        fs::write(&file, "start").unwrap();
        let mut state = Root::default();
        assert_eq!(state.poll(&path).unwrap(), 1);
        fs::write(&file, "updated").unwrap();
        fs::write(path.join("1.PART"), "ignored").unwrap();
        std::os::unix::fs::symlink(&file, path.join("alias")).unwrap();
        assert_eq!(state.poll(&path).unwrap(), 1);
        assert!(state.pending.is_empty());
        for _ in 0..2 {
            state.poll(&path).unwrap();
            assert!(state.pending.contains_key(&file))
        }
        state.known.insert(file.clone(), state.pending[&file]);
        state.poll(&path).unwrap();
        assert!(state.pending.is_empty());
        fs::remove_dir_all(path).unwrap();
    }
}
