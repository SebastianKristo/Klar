// macOS directory metadata in batches. No path supplied by the kernel is
// joined until the record's bounds and component name have been validated.
use std::{
    ffi::OsStr,
    fs,
    os::unix::{ffi::OsStrExt, fs::OpenOptionsExt, io::AsRawFd},
    path::{Path, PathBuf},
};
#[repr(C)]
struct AttrList {
    count: u16,
    reserved: u16,
    common: u32,
    volume: u32,
    directory: u32,
    file: u32,
    fork: u32,
}
extern "C" {
    fn getattrlistbulk(
        fd: i32,
        attributes: *mut AttrList,
        buffer: *mut u8,
        size: usize,
        options: u64,
    ) -> i32;
}
fn word(b: &[u8], i: usize) -> Option<u32> {
    Some(u32::from_ne_bytes(b.get(i..i + 4)?.try_into().ok()?))
}
fn entry(record: &[u8]) -> Option<(&[u8], i64)> {
    // length, attribute_set_t, attrreference_t, fsobj_type_t, optional off_t
    if word(record, 4)? & 9 != 9 {
        return None;
    }
    let start = 24usize.checked_add(word(record, 24)? as usize)?;
    let name = record
        .get(start..start.checked_add(word(record, 28)? as usize)?)?
        .strip_suffix(&[0])?;
    if name.is_empty() || name.contains(&47) || name.contains(&0) {
        return None;
    }
    let size = match word(record, 32)? {
        1 if word(record, 16)? & 0x200 != 0 => {
            i64::from_ne_bytes(record.get(36..44)?.try_into().ok()?).max(0)
        }
        1 => return None,
        2 => -1,
        _ => 0,
    };
    Some((name, size))
}
pub fn directory(
    dir: &Path,
    stack: &mut Vec<PathBuf>,
    buffer: &mut [u8],
    stop: extern "C" fn() -> bool,
) -> Option<i64> {
    let handle = fs::OpenOptions::new()
        .read(true)
        .custom_flags(0x100000 | 0x100)
        .open(dir)
        .ok()?; // O_DIRECTORY | O_NOFOLLOW
    let mut attrs = AttrList {
        count: 5,
        reserved: 0,
        common: 0x80000009,
        volume: 0,
        directory: 0,
        file: 0x200,
        fork: 0,
    };
    let mut total = 0i64;
    loop {
        if stop() {
            return Some(-1);
        }
        let n = unsafe {
            getattrlistbulk(
                handle.as_raw_fd(),
                &mut attrs,
                buffer.as_mut_ptr(),
                buffer.len(),
                1,
            )
        };
        if n < 0 {
            return None;
        }
        if n == 0 {
            return Some(total);
        }
        let mut remaining = &buffer[..];
        for _ in 0..n {
            let len = word(remaining, 0)? as usize;
            let (name, size) = entry(remaining.get(..len)?)?;
            if name[0] != b'.' {
                if size < 0 {
                    stack.push(dir.join(OsStr::from_bytes(name)))
                } else {
                    total = total.saturating_add(size)
                }
            }
            remaining = &remaining[len..];
        }
    }
}
#[test]
fn malformed_records() {
    for len in 0..50 {
        assert!(entry(&vec![0; len]).is_none())
    }
    let mut b = [255; 48];
    b[32] = 1;
    assert!(entry(&b).is_none());
}

#[test]
fn reads_actual_batches() {
    extern "C" fn running() -> bool {
        false
    }
    let dir = std::env::temp_dir().join(format!("klar-bulk-{}", std::process::id()));
    fs::create_dir(&dir).unwrap();
    fs::create_dir(dir.join("mappe")).unwrap();
    fs::write(dir.join(".hidden"), b"ignore").unwrap();
    std::os::unix::fs::symlink(&dir, dir.join("link")).unwrap();
    for i in 0..100 {
        fs::write(dir.join(format!("æøå-{i}")), b"abc").unwrap();
    }
    let mut dirs = Vec::new();
    let n = directory(&dir, &mut dirs, &mut [0; 1024], running);
    fs::remove_dir_all(&dir).unwrap();
    assert_eq!(n, Some(300));
    assert_eq!(dirs, vec![dir.join("mappe")]);
}
