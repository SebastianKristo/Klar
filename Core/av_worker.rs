#[cfg(klar_archive_test)]
#[path = "../Endpoint/verdict.rs"]
mod verdict;
#[cfg(klar_descriptor_worker)]
#[path = "../Endpoint/transport.rs"]
#[allow(dead_code)]
mod transport;
#[cfg(any(klar_archive_test,klar_descriptor_worker))]
#[path = "../Endpoint/host.rs"]
mod host;
mod av;
mod av_wire;
mod guard;
mod schedule;
use std::collections::{HashMap, HashSet};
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
    sync::{
        atomic::{AtomicUsize, Ordering},
        Mutex,
    },
};
type Ptr = *mut c_void;
extern "C" {
    fn clock() -> core::ffi::c_ulong;
    fn pthread_get_qos_class_np(thread: Ptr, class: *mut u32, relative: *mut i32) -> i32;
    fn pthread_self() -> Ptr;
    fn pthread_set_qos_class_self_np(class: u32, relative: i32) -> i32;
    fn dlopen(name: *const c_char, flags: i32) -> Ptr;
    fn dlsym(handle: Ptr, name: *const c_char) -> Ptr;
    fn CC_SHA256_Init(ctx: Ptr) -> i32;
    fn CC_SHA256_Update(ctx: Ptr, p: *const u8, n: u32) -> i32;
    fn CC_SHA256_Final(out: *mut u8, ctx: Ptr) -> i32;
}
fn hex(bytes: &[u8]) -> String {
    if bytes.is_empty() { return String::new(); }
    let mut out=vec![0u8;bytes.len()*2];
    assert!(unsafe { av_wire::klar_av_hex(bytes.as_ptr(),bytes.len(),out.as_mut_ptr(),out.len(),false) });
    String::from_utf8(out).expect("ASCII hex")
}

fn request_path(token:&str) -> io::Result<PathBuf> {
    let mut raw=vec![0u8;token.len()/2];
    if !unsafe { av_wire::klar_av_hex(token.as_ptr(),token.len(),raw.as_mut_ptr(),raw.len(),true) } {
        return Err(io::ErrorKind::InvalidData.into());
    }
    Ok(PathBuf::from(OsStr::from_bytes(&raw)))
}

#[test]
fn never_truncate_bad_requests() {
    for token in ["", "2f0", "zz", "00", "2f0061"] {
        assert!(request_path(token).is_err());
    }
    let bytes=b"/ab c\n\xff";
    assert_eq!(request_path(&hex(bytes)).unwrap().as_os_str().as_bytes(),bytes);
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
    table: Mutex<Vec<u8>>,
}
// The libclamav engine is compiled once, immutable while scanning, and
// never freed until process exit. Each scan has its own fd and options.
unsafe impl Sync for Engine {}
impl Engine {
    fn cache(&self, key: &[u8; 32], status: i32) -> bool {
        let mut t = self.table.lock().unwrap();
        unsafe { av::klar_av_cache(t.as_mut_ptr(), key.as_ptr(), status) == 1 }
    }
    fn batch(&self, paths: &mut Vec<(u64, PathBuf)>) -> (usize, usize, usize) {
        if paths.is_empty() {
            return (0, 0, 0);
        }
        let expected = paths.len();
        let groups = group_paths(paths);
        let cursor = AtomicUsize::new(0);
        let threads = if groups.len()==1 {1} else {
            let cores = std::thread::available_parallelism().map_or(2, usize::from);
            schedule::klar_scan_workers(cores as u32,groups.len() as u32,0,
                                        guard::klar_av_mac_pressure(),4) as usize
        };
        let retry = Mutex::new(Vec::new());
        let run = || {
            let mut buf = vec![0u8; 256 * 1024];
            let mut stats = (0, 0, 0);
            // Scoped workers exit at the end of this request. Live
            // events (up to 48) retain their background priority.
            if threads > 1 && groups.len() > 48 {
                unsafe {
                    pthread_set_qos_class_self_np(0x19, 0);
                }
            }
            while let Some(group) = groups.get(cursor.fetch_add(1, Ordering::Relaxed)) {
                let mut copies = HashSet::new();
                for path in group.iter() {
                    let pool = if !group.rest.is_empty() {
                        Some(&mut copies)
                    } else {
                        None
                    };
                    match self.file(path, &mut buf, pool) {
                        Ok(-1) => stats.1 += 1,
                        Ok(0 | 1) => stats.0 += 1,
                        Ok(4) => retry.lock().unwrap().push(path),
                        _ => stats.2 += 1,
                    }
                }
            }
            stats
        };
        // A single live event needs neither another OS thread nor a QoS
        // change on this persistent worker. Keep the same retry accounting.
        let mut result = if threads == 1 { run() } else {
            std::thread::scope(|scope| {
                let jobs: Vec<_> = (0..threads).map(|_| scope.spawn(&run)).collect();
                jobs.into_iter().map(|j| j.join().unwrap())
                    .fold((0, 0, 0), |a, b| (a.0 + b.0, a.1 + b.1, a.2 + b.2))
            })
        };
        // Retry changed files and timeouts once, without competing workers.
        // Reopen and hash again. Never reuse an incomplete verdict.
        let retry = retry.into_inner().unwrap();
        if !retry.is_empty() {
            let mut buf = vec![0u8; 256 * 1024];
            for path in retry {
                match self.file(path, &mut buf, None) {
                    Ok(-1) => result.1 += 1,
                    Ok(0 | 1) => result.0 += 1,
                    _ => result.2 += 1,
                }
            }
        }
        assert_eq!(guard::klar_batch_complete(expected as u32, result.0 as u32,
            result.1 as u32, result.2 as u32, 0), 1, "incomplete antivirus batch");
        paths.clear();
        result
    }
    fn file(
        &self,
        path: &Path,
        buffer: &mut [u8],
        copies: Option<&mut HashSet<[u8; 32]>>,
    ) -> io::Result<i32> {
        use std::os::fd::AsRawFd;
        let mut f = fs::OpenOptions::new()
            .read(true)
            .custom_flags(0x100 | 4)
            .open(path)?; // Darwin O_NOFOLLOW | O_NONBLOCK
        let m = f.metadata()?;
        if !m.is_file() || guard::klar_av_size_allowed(m.len()) == 0 {
            return Err(io::ErrorKind::InvalidData.into());
        }
        let name = CString::new(path.as_os_str().as_bytes())?;
        let mut content = [0u8; 32];
        let mut ctx = [0u64; 32];
        let c = ctx.as_mut_ptr().cast();
        let mut key = [0u8; 32];
        unsafe {
            if CC_SHA256_Init(c) != 1 {
                return Ok(3);
            }
            loop {
                let n = f.read(buffer)?;
                if n == 0 {
                    break;
                }
                if CC_SHA256_Update(c, buffer.as_ptr(), n as u32) != 1 {
                    return Ok(3);
                }
            }
            if CC_SHA256_Final(content.as_mut_ptr(), c) != 1
                || CC_SHA256_Init(c) != 1
                || CC_SHA256_Update(
                    c,
                    name.as_ptr().cast(),
                    name.as_bytes_with_nul().len() as u32,
                ) != 1
                || CC_SHA256_Update(c, content.as_ptr(), 32) != 1
                || CC_SHA256_Final(key.as_mut_ptr(), c) != 1
            {
                return Ok(3);
            }
        }
        let stable = |f: &fs::File| -> io::Result<bool> {
            Ok(stamp(&m) == stamp(&f.metadata()?)
                && stamp(&m) == stamp(&fs::symlink_metadata(path)?))
        };
        if !stable(&f)? {
            return Ok(4);
        }
        if self.cache(&key, -1) {
            return Ok(-1);
        }
        let mut pool = copies.filter(|_| m.mode() & 0o111 == 0);
        if pool.as_ref().is_some_and(|set| set.contains(&content)) {
            self.cache(&key, 0);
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
            return Ok(4);
        }
        let status = unsafe { av::verdict(status, virus) };
        #[cfg(klar_archive_test)]
        include!("../Endpoint/probe.rs");
        if status == 1 {
            let alert = unsafe { CStr::from_ptr(virus) }.to_bytes();
            println!("F {} {}", hex(name.as_bytes()), hex(alert));
        } else if status != 0 {
            return Ok(status);
        }
        if status == 0 {
            if let Some(seen) = pool.as_mut() {
                seen.insert(content);
            }
        }
        self.cache(&key, status);
        Ok(status)
    }
}
// Avoid an allocation for every singleton in an 8192-file batch.
struct PathGroup { first:PathBuf, rest:Vec<PathBuf> }
impl PathGroup {
    fn iter(&self)->impl Iterator<Item=&PathBuf> {
        std::iter::once(&self.first).chain(&self.rest)
    }
}
fn group_paths(paths: &mut Vec<(u64, PathBuf)>) -> Vec<PathGroup> {
    if paths.len()==1 {
        return vec![PathGroup {first: std::mem::take(&mut paths[0].1), rest:Vec::new()}];
    }
    let costs: Vec<_> = paths.iter().map(|(size, path)| {
        schedule::cost(path.as_os_str().as_bytes(), *size)
    }).collect();
    let mut order = vec![0; paths.len()];
    schedule::scan_order(&costs, &mut order);
    let mut keys = HashMap::new();
    let mut groups: Vec<PathGroup> = Vec::with_capacity(paths.len());
    for i in order {
        let (size, path) = std::mem::take(&mut paths[i as usize]);
        let raw = path.as_os_str().as_bytes();
        if unsafe { guard::klar_data_copy(raw.as_ptr(), raw.len()) } != 0 {
            let index = *keys
                .entry((size, path.file_name().unwrap_or_default().to_owned()))
                .or_insert(groups.len());
            if index < groups.len() {
                groups[index].rest.push(path);
                continue;
            }
        }
        groups.push(PathGroup { first:path, rest:Vec::new() });
    }
    groups
}
// Consume one request before replying, even when an update raced preload.
// Closing the pipe early would make the client see EPIPE instead of RELOAD.
fn reload_request() -> io::Result<()> {
    if cfg!(klar_descriptor_worker) { return Err(io::ErrorKind::Interrupted.into()); }
    if io::stdin().lock().lines().next().transpose()?.is_some() {
        println!("RELOAD");
    }
    Ok(())
}

fn main() -> io::Result<()> {
    #[cfg(klar_descriptor_worker)]
    let channel = {
        use std::os::fd::BorrowedFd;
        extern "C" { fn geteuid() -> u32; fn getuid() -> u32; }
        if unsafe { geteuid() == 0 || getuid() != geteuid() } {
            return Err(io::ErrorKind::PermissionDenied.into());
        }
        let socket = std::os::unix::net::UnixStream::from(unsafe { BorrowedFd::borrow_raw(0) }.try_clone_to_owned()?);
        socket.peer_addr()?;
        socket
    };
    let base = match std::env::args().nth(1).as_deref() {
        Some("/opt/homebrew") => "/opt/homebrew",
        Some("/usr/local") => "/usr/local",
        _ => return Ok(()),
    };
    // Distribution builds use the signed libraries inside the app.
    // Never fall back to a system copy if the bundled engine is broken.
    let lib = if cfg!(klar_distribution) {
        CString::new("@executable_path/../Frameworks/libclamav.12.dylib")?
    } else {
        CString::new(format!("{base}/lib/libclamav.12.dylib"))?
    };
    #[cfg(not(klar_archive_test))]
    let db = PathBuf::from(format!("{base}/var/lib/clamav"));
    #[cfg(klar_archive_test)]
    let db = PathBuf::from("testdb");
    let generation = db_stamp(&db)?;
    let timing = std::env::var_os("KLAR_AV_TIMING").is_some();
    let started = std::time::Instant::now();
    let engine = unsafe {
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
        let db_path = CString::new(db.as_os_str().as_bytes())?;
        // Only raise the priority of a synchronous user request. Speculative
        // preparation and live events stay at their inherited priority.
        let mut previous = 0u32;
        let mut relative = 0i32;
        let raised = std::env::args().nth(2).as_deref() == Some("--foreground")
            && pthread_get_qos_class_np(pthread_self(), &mut previous, &mut relative) == 0
            && previous != 0 && previous < 0x19
            && pthread_set_qos_class_self_np(0x19, 0) == 0;
        let mut obsolete = false;
        let cpu_start = if timing { clock() } else { 0 };
        let mut load = std::time::Duration::ZERO;
        let engine = av::open_with_progress(&api, db_path.as_ptr(), |count| {
            load = started.elapsed();
            if timing { eprintln!("load={:.3}s signatures={count} cpu={:.3}s qos={previous:x} raised={raised}",load.as_secs_f64(),clock().wrapping_sub(cpu_start) as f64/1e6); }
            obsolete = db_stamp(&db).map_or(true, |snapshot| snapshot != generation);
            if !obsolete && std::env::var_os("KLAR_READY_SIGNAL").is_some() {
                eprintln!("KLAR_AV_COMPILING");
            }
            !obsolete
        });
        if timing && !engine.is_null() {
            eprintln!("compile={:.3}s total_cpu={:.3}s", (started.elapsed()-load).as_secs_f64(),clock().wrapping_sub(cpu_start) as f64/1e6);
        }
        if raised {
            pthread_set_qos_class_self_np(previous, relative);
        }
        if obsolete { return reload_request(); }
        if engine.is_null() {
            return Ok(());
        }
        Engine {
            engine,
            scan: std::mem::transmute(sym("cl_scandesc")),
            table: Mutex::new(vec![0; av::SLOTS * 33]),
        }
    };
    #[cfg(any(klar_archive_test,klar_descriptor_worker))]
    let engine = Box::leak(Box::new(engine));
    #[cfg(any(klar_archive_test,klar_descriptor_worker))]
    host::attach(engine,db.clone(),generation.clone())?;
    // Out-of-band signal. Never mix diagnostics with scan verdicts.
    if std::env::var_os("KLAR_READY_SIGNAL").is_some() {
        if generation != db_stamp(&db)? { return reload_request(); }
        eprintln!("KLAR_AV_READY");
    }
    #[cfg(klar_descriptor_worker)]
    if cfg!(klar_descriptor_worker) {
        if generation != db_stamp(&db)? { return reload_request(); }
        return transport::serve(channel, host::scan_fd);
    }
    for line in io::stdin().lock().lines() {
        let line = line?;
        if generation != db_stamp(&db)? {
            println!("RELOAD");
            break;
        }
        let mut stack = vec![];
        for part in line.split_whitespace() {
            stack.push(request_path(part)?);
        }
        let (mut count, mut hits, mut errors) = (0, 0, 0);
        let mut links = 0usize;
        let mut pending = Vec::new();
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
                pending.push((m.len(), p));
                if pending.len() == 8192 {
                    let (n, h, e) = engine.batch(&mut pending);
                    count += n;
                    hits += h;
                    errors += e;
                }
            } else if m.file_type().is_symlink() {
                links += 1;
            } else {
                errors += 1
            }
        }
        if generation != db_stamp(&db)? {
            println!("RELOAD");
            break;
        }
        let (n, h, e) = engine.batch(&mut pending);
        count += n;
        hits += h;
        errors += e;
        if generation != db_stamp(&db)? {
            println!("RELOAD");
            break;
        }
        println!("D {count} {hits} {errors} {links}");
        io::stdout().flush()?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    static CALLS: AtomicUsize = AtomicUsize::new(0);
    unsafe extern "C" fn clean(
        _: i32,
        _: *const c_char,
        _: *mut *const c_char,
        _: Ptr,
        _: Ptr,
        _: *mut u32,
    ) -> i32 {
        CALLS.fetch_add(1, Ordering::Relaxed);
        0
    }
    #[test]
    fn copies_still_read_and_verified() {
        let root = std::env::temp_dir().join(format!("klar-copy-{}", std::process::id()));
        let paths = ["a", "b", "c"].map(|name| root.join(name).join("file.3mf"));
        for p in &paths {
            fs::create_dir_all(p.parent().unwrap()).unwrap();
            fs::write(p, b"1234").unwrap();
        }
        let engine = Engine {
            engine: ptr::null_mut(),
            scan: clean,
            table: Mutex::new(vec![0; av::SLOTS * 33]),
        };
        let batch = || paths.iter().map(|p| (4, p.clone())).collect::<Vec<_>>();
        assert_eq!(engine.batch(&mut batch()), (1, 2, 0));
        assert_eq!(CALLS.load(Ordering::Relaxed), 1);
        fs::write(&paths[1], b"4321").unwrap();
        assert_eq!(engine.batch(&mut batch()), (1, 2, 0));
        assert_eq!(CALLS.load(Ordering::Relaxed), 2);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn timeout_never_cached() {
        static ATTEMPTS: AtomicUsize = AtomicUsize::new(0);
        unsafe extern "C" fn timeout(
            _: i32,
            _: *const c_char,
            _: *mut *const c_char,
            _: Ptr,
            _: Ptr,
            _: *mut u32,
        ) -> i32 {
            ATTEMPTS.fetch_add(1, Ordering::Relaxed);
            21
        }
        let path = std::env::temp_dir().join(format!("klar-timeout-{}", std::process::id()));
        fs::write(&path, b"data").unwrap();
        let engine = Engine {
            engine: ptr::null_mut(),
            scan: timeout,
            table: Mutex::new(vec![0; av::SLOTS * 33]),
        };
        for _ in 0..2 {
            assert_eq!(engine.batch(&mut vec![(4, path.clone())]), (0, 0, 1));
        }
        fs::remove_file(path).unwrap();
        assert_eq!(ATTEMPTS.load(Ordering::Relaxed), 4);
    }
}


#[test]
fn grouping_preserves_every_path_and_keeps_distinct_inputs_separate() {
    let mut paths:Vec<_>=["/a/p.png","/b/p.png","/c/run","/d/run","/e/p.png"]
        .into_iter().enumerate().map(|(i,p)|(if i==4 {9} else {8},PathBuf::from(p))).collect();
    let mut expected:Vec<_>=paths.iter().map(|x|x.1.clone()).collect();
    let groups=group_paths(&mut paths);
    assert_eq!(groups.len(),4);
    let mut actual:Vec<_>=groups.iter().flat_map(PathGroup::iter).cloned().collect();
    actual.sort();
    expected.sort();
    assert_eq!(actual,expected);
    let mut one=vec![(0,PathBuf::from("/test"))];
    assert_eq!(group_paths(&mut one)[0].first, PathBuf::from("/test"));
}
