// Called from a bounded background queue, never directly on the ES callback.
// The scanner receives the opened descriptor. It must not reopen the path.
use super::{klar_verdict, Identity};
use std::{
    ffi::{c_char, CString, OsStr},
    fs::{self, Metadata, OpenOptions},
    os::unix::{
        ffi::OsStrExt,
        fs::{MetadataExt, OpenOptionsExt},
        io::AsRawFd,
    },
    path::Path,
};

type Scan = unsafe extern "C" fn(i32, *const c_char) -> i32;
fn identity(m: &Metadata) -> Identity {
    [
        m.dev(),
        m.ino(),
        m.len(),
        m.ctime() as u64,
        m.ctime_nsec() as u64,
    ]
}

fn inspect(path: &[u8], expected: &Identity, scan: Scan) -> Option<i32> {
    let name = CString::new(path).ok()?;
    let path = Path::new(OsStr::from_bytes(path));
    if !path.is_absolute() {
        return None;
    }
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(0x100 | 4)
        .open(path)
        .ok()?;
    let before = file.metadata().ok()?;
    if !before.is_file() || identity(&before) != *expected {
        return None;
    }
    let status = unsafe { scan(file.as_raw_fd(), name.as_ptr()) };
    if !matches!(status, 0 | 1)
        || identity(&file.metadata().ok()?) != *expected
        || identity(&fs::symlink_metadata(path).ok()?) != *expected
    {
        return None;
    }
    // A full table must never prevent denial of this confirmed event.
    unsafe {
        klar_verdict(expected, status);
    }
    Some(status)
}

#[no_mangle]
pub unsafe extern "C" fn klar_exec_inspect(
    path: *const u8,
    len: usize,
    expected: *const Identity,
    scan: Option<Scan>,
) -> i32 {
    let (Some(id), Some(scanner)) = (expected.as_ref(), scan) else {
        return 3;
    };
    if path.is_null() || len == 0 || len > 4096 {
        return 3;
    }
    inspect(std::slice::from_raw_parts(path, len), id, scanner).unwrap_or(3)
}

#[test]
fn inspect_only_the_event_file() {
    use std::ffi::CStr;
    unsafe extern "C" fn alert(_: i32, _: *const c_char) -> i32 {
        1
    }
    unsafe extern "C" fn missed(_: i32, _: *const c_char) -> i32 {
        4
    }
    unsafe extern "C" fn changed(_: i32, name: *const c_char) -> i32 {
        let p = OsStr::from_bytes(CStr::from_ptr(name).to_bytes());
        let _ = fs::write(p, b"replacement");
        1
    }
    let dir = std::env::temp_dir().join(format!("klar-event-{}", std::process::id()));
    fs::create_dir(&dir).unwrap();
    let p = dir.join("executable");
    fs::write(&p, b"test").unwrap();
    let id = identity(&fs::metadata(&p).unwrap());
    let bytes = p.as_os_str().as_bytes();
    assert_eq!(inspect(bytes, &id, missed), None);
    assert_eq!(inspect(bytes, &id, alert), Some(1));
    assert_eq!(inspect(bytes, &id, changed), None);
    assert_eq!(inspect(bytes, &id, alert), None);
    fs::remove_file(p).unwrap();
    fs::remove_dir(dir).unwrap();
}
