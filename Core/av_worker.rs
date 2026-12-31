mod av;
use std::{
    ffi::{c_char, c_void, CStr, CString, OsStr},
    fs,
    io::{self, BufRead, Read, Write},
    os::unix::{
        ffi::OsStrExt,
        fs::{MetadataExt, OpenOptionsExt},
    },
    path::{Path, PathBuf},
    ptr,
};
type Ptr = *mut c_void;
extern "C" {
    fn dlopen(name: *const c_char, flags: i32) -> Ptr;
    fn dlsym(handle: Ptr, name: *const c_char) -> Ptr;
    fn CC_SHA256_Init(ctx: Ptr) -> i32;
    fn CC_SHA256_Update(ctx: Ptr, p: *const u8, n: u32) -> i32;
    fn CC_SHA256_Final(out: *mut u8, ctx: Ptr) -> i32;
}
fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}
fn stamp(m: &fs::Metadata) -> [u64; 5] {
    [
        m.dev(),
        m.ino(),
        m.len(),
        m.ctime() as u64,
        m.ctime_nsec() as u64,
    ]
}
fn db_stamp(dir: &Path) -> io::Result<Vec<(PathBuf, [u64; 5])>> {
    let mut entries = vec![];
    for e in fs::read_dir(dir)? {
        let path = e?.path();
        let m = fs::symlink_metadata(&path)?;
        if !m.is_file() {
            return Err(io::ErrorKind::InvalidData.into());
        }
        entries.push((path, stamp(&m)));
    }
    entries.sort();
    Ok(entries)
}
struct Engine {
    engine: Ptr,
    scan: unsafe extern "C" fn(i32, *const c_char, *mut *const c_char, Ptr, Ptr, *mut u32) -> i32,
    table: Vec<u8>,
    buffer: Vec<u8>,
}
impl Engine {
    fn file(&mut self, path: &Path) -> io::Result<i32> {
        use std::os::fd::AsRawFd;
        let mut f = fs::OpenOptions::new()
            .read(true)
            .custom_flags(0x100 | 4)
            .open(path)?; // Darwin O_NOFOLLOW | O_NONBLOCK
        let m = f.metadata()?;
        if !m.is_file() || m.len() > 400 * 1024 * 1024 {
            return Err(io::ErrorKind::InvalidData.into());
        }
        let name = CString::new(path.as_os_str().as_bytes())?;
        let mut ctx = [0u64; 32];
        let c = ctx.as_mut_ptr().cast();
        let mut key = [0u8; 32];
        unsafe {
            if CC_SHA256_Init(c) != 1
                || CC_SHA256_Update(
                    c,
                    name.as_ptr().cast(),
                    name.as_bytes_with_nul().len() as u32,
                ) != 1
            {
                return Ok(3);
            }
            loop {
                let n = f.read(&mut self.buffer)?;
                if n == 0 {
                    break;
                }
                if CC_SHA256_Update(c, self.buffer.as_ptr(), n as u32) != 1 {
                    return Ok(3);
                }
            }
            if CC_SHA256_Final(key.as_mut_ptr(), c) != 1 {
                return Ok(3);
            }
        }
        let stable = |f: &fs::File| -> io::Result<bool> {
            Ok(stamp(&m) == stamp(&f.metadata()?)
                && stamp(&m) == stamp(&fs::symlink_metadata(path)?))
        };
        if !stable(&f)? {
            return Ok(3);
        }
        let cache = self.table.as_mut_ptr();
        if unsafe { av::klar_av_cache(cache, key.as_ptr(), -1) } == 1 {
            return Ok(-1);
        }
        let mut virus = ptr::null();
        io::Seek::rewind(&mut f)?;
        let status = unsafe {
            (self.scan)(
                f.as_raw_fd(),
                name.as_ptr(),
                &mut virus,
                ptr::null_mut(),
                self.engine,
                av::options().as_mut_ptr(),
            )
        };
        if !stable(&f)? {
            return Ok(3);
        }
        if status == 1 && !virus.is_null() {
            let alert = unsafe { CStr::from_ptr(virus) }.to_bytes();
            if alert.starts_with(b"Heuristics.Limits.Exceeded") {
                return Ok(3);
            }
            println!("F {} {}", hex(name.as_bytes()), hex(alert));
        } else if status != 0 {
            return Ok(3);
        }
        unsafe { av::klar_av_cache(cache, key.as_ptr(), status) };
        Ok(status)
    }
}
fn main() -> io::Result<()> {
    let base = match std::env::args().nth(1).as_deref() {
        Some("/opt/homebrew") => "/opt/homebrew",
        Some("/usr/local") => "/usr/local",
        _ => return Ok(()),
    };
    let lib = CString::new(format!("{base}/lib/libclamav.12.dylib"))?;
    let db = PathBuf::from(format!("{base}/var/lib/clamav"));
    let generation = db_stamp(&db)?;
    let mut engine = unsafe {
        let handle = dlopen(lib.as_ptr(), 2);
        if handle.is_null() {
            return Ok(());
        }
        let sym = |s: &str| {
            let p = dlsym(handle, CString::new(s).unwrap().as_ptr());
            assert!(!p.is_null());
            p
        };
        let api: av::Api = std::mem::transmute(
            [
                "cl_init",
                "cl_engine_new",
                "cl_load",
                "cl_engine_compile",
                "cl_retver",
                "cl_engine_set_num",
                "cl_engine_free",
                "cl_scanfile",
            ]
            .map(sym),
        );
        let engine = av::klar_av_open(&api, CString::new(db.as_os_str().as_bytes())?.as_ptr());
        if engine.is_null() {
            return Ok(());
        }
        Engine {
            engine,
            scan: std::mem::transmute(sym("cl_scandesc")),
            table: vec![0; av::SLOTS * 33],
            buffer: vec![0; 256 * 1024],
        }
    };
    for line in io::stdin().lock().lines() {
        let line = line?;
        if generation != db_stamp(&db)? {
            println!("RELOAD");
            break;
        }
        let mut stack = vec![];
        for part in line.split_whitespace() {
            let raw = part
                .as_bytes()
                .chunks_exact(2)
                .map(|p| u8::from_str_radix(std::str::from_utf8(p).unwrap(), 16).unwrap())
                .collect::<Vec<_>>();
            stack.push(PathBuf::from(OsStr::from_bytes(&raw)));
        }
        let (mut count, mut hits, mut errors) = (0, 0, 0);
        while let Some(p) = stack.pop() {
            let Ok(m) = fs::symlink_metadata(&p) else {
                errors += 1;
                continue;
            };
            if m.is_dir() {
                if p.file_name() == Some(OsStr::new(".Klar-Karantene")) {
                    continue;
                }
                let Ok(entries) = fs::read_dir(p) else {
                    errors += 1;
                    continue;
                };
                for e in entries {
                    match e {
                        Ok(e) => stack.push(e.path()),
                        Err(_) => errors += 1,
                    }
                }
            } else if m.is_file() {
                match engine.file(&p) {
                    Ok(-1) => hits += 1,
                    Ok(0 | 1) => count += 1,
                    _ => errors += 1,
                }
            } else {
                errors += 1
            }
        }
        if generation != db_stamp(&db)? {
            println!("RELOAD");
            break;
        }
        println!("D {count} {hits} {errors}");
        io::stdout().flush()?;
    }
    Ok(())
}
