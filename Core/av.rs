// libclamav 1.4/1.5 public C ABI. Keep the engine and its positive-clean
// cache inside a disposable worker process, never in the UI process.
use core::ffi::{c_char, c_void};
type Ptr = *mut c_void;
#[repr(C)]
pub struct Api {
    init: unsafe extern "C" fn(u32) -> i32,
    new: unsafe extern "C" fn() -> Ptr,
    load: unsafe extern "C" fn(*const c_char, Ptr, *mut u32, u32) -> i32,
    compile: unsafe extern "C" fn(Ptr) -> i32,
    version: unsafe extern "C" fn() -> *const c_char,
    set: unsafe extern "C" fn(Ptr, i32, i64) -> i32,
    free: unsafe extern "C" fn(Ptr) -> i32,
    scan: unsafe extern "C" fn(*const c_char, *mut *const c_char, Ptr, Ptr, *mut u32) -> i32,
}
#[no_mangle]
pub unsafe extern "C" fn klar_av_open(api: &Api, db: *const c_char) -> Ptr {
    open_with_progress(api, db, |_| true)
}

// Both platforms report the transition to compilation. This callback
// cannot turn a failed load into a successful one or mark the engine ready.
#[no_mangle]
pub unsafe extern "C" fn klar_av_open_checked(
    api: &Api, db: *const c_char, loaded: extern "C" fn(u32) -> u32,
) -> Ptr {
    open_with_progress(api, db, |count| loaded(count) == 1)
}

// Signal the end of signature loading separately from compilation. A loaded
// database alone never means the engine is ready to scan.
pub unsafe fn open_with_progress(
    api: &Api,
    db: *const c_char,
    loaded: impl FnOnce(u32) -> bool,
) -> Ptr {
    let v = (api.version)();
    if v.is_null()
        || *v != 49
        || *v.add(1) != 46
        || !matches!(*v.add(2), 52 | 53)
        || *v.add(3) != 46
        || (api.init)(0) != 0
    {
        return core::ptr::null_mut();
    }
    let engine = (api.new)();
    if engine.is_null() {
        return engine;
    }
    let mut signatures = 0;
    // Leave ClamAV's native archive cache at its default. Klar's outer
    // SHA-256 cache is scoped to the same worker and database generation.
    if (api.set)(engine, 0, 1024 * 1024 * 1024) != 0
        // CL_ENGINE_AC_MAXDEPTH. Compile a deeper pattern index without
        // changing signature selection, parser options or file limits.
        || (api.set)(engine, 12, if cfg!(target_os = "macos") { 5 } else { 4 }) != 0
        || (api.set)(engine, 1, 400 * 1024 * 1024) != 0
        // CL_ENGINE_MAX_SCANTIME in milliseconds (libclamav 1.4 and 1.5).
        || (api.set)(engine, 31, 180_000) != 0
        || (api.load)(db, engine, &mut signatures, 0x200a) != 0
        || signatures == 0
    {
        (api.free)(engine);
        return core::ptr::null_mut();
    }
    // A concurrent database replacement makes the engine unusable.
    // Discard it before spending time compiling obsolete signatures.
    if !loaded(signatures) || (api.compile)(engine) != 0 {
        (api.free)(engine);
        return core::ptr::null_mut();
    }
    engine
}
pub fn options() -> [u32; 5] {
    // Heuristics, all supported parsers, report exceeded scan limits.
    [4, 0x1fff, 4, 0, 0]
}
#[no_mangle]
pub unsafe extern "C" fn klar_av_file(
    api: &Api,
    engine: Ptr,
    path: *const c_char,
    virus: *mut *const c_char,
) -> i32 {
    // Windows holds the same file handle without write sharing throughout
    // both attempts. Reset the output pointer to prevent stale verdicts.
    for attempt in 0..2 {
        if !virus.is_null() {
            *virus = core::ptr::null();
        }
        let status = (api.scan)(
            path,
            virus,
            core::ptr::null_mut(),
            engine,
            options().as_mut_ptr(),
        );
        let code = verdict(
            status,
            if status != 1 || virus.is_null() {
                core::ptr::null()
            } else {
                *virus
            },
        );
        if code != 4 || attempt == 1 {
            return code;
        }
    }
    3
}

// Shared by cl_scandesc on Mac and cl_scanfile on Windows.
// 0 clean, 1 named alert, 3 incomplete, 4 transient timeout.
pub unsafe fn verdict(status: i32, label: *const c_char) -> i32 {
    match status {
        0 => 0,
        21 => 4,
        1 if !label.is_null() => {
            let name = core::ffi::CStr::from_ptr(label).to_bytes();
            if name.starts_with(b"Heuristics.Limits.Exceeded.MaxScanTime") {
                4
            } else if name.is_empty() || name.starts_with(b"Heuristics.Limits.Exceeded") {
                3
            } else {
                1
            }
        }
        _ => 3,
    }
}
#[test]
fn alerts_require_a_name() {
    unsafe {
        assert_eq!(verdict(1, core::ptr::null()), 3);
        assert_eq!(verdict(1, c"".as_ptr()), 3);
        assert_eq!(verdict(1, c"Test.File".as_ptr()), 1);
        assert_eq!(verdict(1, c"Heuristics.Limits.Exceeded.Files".as_ptr()), 3);
        assert_eq!(verdict(21, core::ptr::null()), 4);
        assert_eq!(
            verdict(1, c"Heuristics.Limits.Exceeded.MaxScanTime".as_ptr()),
            4
        );
    }
}
pub const SLOTS: usize = 65536;
#[no_mangle]
pub unsafe extern "C" fn klar_av_cache(table: *mut u8, key: *const u8, status: i32) -> i32 {
    if table.is_null() || key.is_null() {
        return 0;
    }
    let key = core::slice::from_raw_parts(key, 32);
    let slot = u16::from_le_bytes([key[0], key[1]]) as usize;
    let mut target = slot;
    for i in 0..8 {
        let candidate = (slot + i) % SLOTS;
        let record = core::slice::from_raw_parts(table.add(candidate * 33), 33);
        if record[32] == 0 {
            target = candidate;
            continue;
        }
        if (0..32).all(|j| record[j] == key[j]) {
            if status == -1 {
                return 1;
            }
            target = candidate;
            break;
        }
    }
    if status == -1 {
        return 0;
    }
    let record = core::slice::from_raw_parts_mut(table.add(target * 33), 33);
    if status != 0 {
        record[32] = 0;
        return 0;
    }
    for i in 0..32 {
        record[i] = key[i];
    }
    record[32] = 1;
    1
}
#[cfg(test)]
#[test]
fn exact_clean_only() {
    let mut table = vec![0; SLOTS * 33];
    let mut key = [0; 32];
    let mut cache = |k: &[u8; 32], s| unsafe { klar_av_cache(table.as_mut_ptr(), k.as_ptr(), s) };
    assert_eq!(cache(&key, -1), 0);
    assert_eq!(cache(&key, 0), 1);
    key[31] = 1;
    assert_eq!(cache(&key, -1), 0);
    key[31] = 0;
    assert_eq!(cache(&key, -1), 1);
    for error in [1, 2, 42] {
        cache(&key, 0);
        assert_eq!(cache(&key, error), 0);
        assert_eq!(cache(&key, -1), 0);
    }
}

#[cfg(test)]
mod engine_test {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering::SeqCst};
    static ATTEMPTS: AtomicUsize = AtomicUsize::new(0);
    unsafe extern "C" fn init(_: u32) -> i32 {
        0
    }
    unsafe extern "C" fn new() -> Ptr {
        core::ptr::dangling_mut::<u8>().cast()
    }
    unsafe extern "C" fn load(_: *const c_char, _: Ptr, count: *mut u32, _: u32) -> i32 {
        *count = 13;
        0
    }
    unsafe extern "C" fn ok(_: Ptr) -> i32 {
        0
    }
    unsafe extern "C" fn fail(_: Ptr) -> i32 {
        1
    }
    unsafe extern "C" fn version() -> *const c_char {
        c"1.5.5".as_ptr()
    }
    unsafe extern "C" fn set(_: Ptr, _: i32, _: i64) -> i32 {
        0
    }
    unsafe extern "C" fn scan(
        _: *const c_char,
        label: *mut *const c_char,
        _: Ptr,
        _: Ptr,
        _: *mut u32,
    ) -> i32 {
        if ATTEMPTS.fetch_add(1, SeqCst) == 0 {
            *label = c"Stale".as_ptr();
            return 21;
        }
        1
    }
    #[test]
    fn load_is_not_ready_and_retry_clears_old_label() {
        let mut api = Api {
            init,
            new,
            load,
            compile: fail,
            version,
            set,
            free: ok,
            scan,
        };
        unsafe {
            let mut count = 0;
            assert!(open_with_progress(&api, c"db".as_ptr(), |n| {
                count = n;
                true
            })
            .is_null());
            assert_eq!(count, 13);
            api.compile = ok;
            assert!(open_with_progress(&api, c"db".as_ptr(), |_| false).is_null());
            extern "C" fn stale(_: u32) -> u32 { 0 }
            extern "C" fn fresh(n: u32) -> u32 { u32::from(n == 13) }
            assert!(klar_av_open_checked(&api, c"db".as_ptr(), stale).is_null());
            assert!(!klar_av_open_checked(&api, c"db".as_ptr(), fresh).is_null());
            let engine = klar_av_open(&api, c"db".as_ptr());
            assert!(!engine.is_null());
            let mut label = core::ptr::null();
            assert_eq!(klar_av_file(&api, engine, c"file".as_ptr(), &mut label), 3);
            assert!(label.is_null());
            assert_eq!(ATTEMPTS.load(SeqCst), 2);
        }
    }
}
