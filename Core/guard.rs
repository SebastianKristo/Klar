// Shared event classification. A flag means "inspect", never a malware verdict.
// 1 active content, 2 container/document, 4 persistence, 8 disguised filename.
fn one(s: &[u8], set: &[&[u8]]) -> bool {
    set.iter().any(|e| s.eq_ignore_ascii_case(e))
}
fn flags(path: &[u8]) -> u32 {
    let mut result = 0;
    let mut file: &[u8] = b"";
    for component in path.split(|c| matches!(c, b'/' | b'\\')) {
        if one(
            component,
            &[b".Klar-Karantene", b"$Recycle.Bin", b".Trash", b".Trashes"],
        ) {
            return 0;
        }
        if one(
            component,
            &[
                b"LaunchAgents",
                b"PrivilegedHelperTools",
                b"StartupItems",
                b"QuickLook",
                b"Services",
                b"Input Methods",
                b"SystemExtensions",
                b"LaunchDaemons",
                b"Startup",
                b"LoginItems",
                b"Extensions",
                b"MacOS",
            ],
        ) {
            result |= 4;
        }
        file = component;
    }
    if one(
        file,
        &[
            b".zshrc",
            b".zprofile",
            b".zshenv",
            b".bash_profile",
            b".bashrc",
            b".profile",
            b"autorun.inf",
            b"Microsoft.PowerShell_profile.ps1",
        ],
    ) {
        result |= 4;
    }
    let mut parts = file.rsplit(|c| *c == b'.');
    let ext = parts.next().unwrap_or_default();
    if let Some(inner) = parts.next() {
        if one(
            ext,
            &[
                b"exe",
                b"cpl",
                b"pif",
                b"msc",
                b"msixbundle",
                b"appx",
                b"appxbundle",
                b"wsf",
                b"wsh",
                b"ws",
                b"sct",
                b"chm",
                b"vba",
                b"ps1xml",
                b"psd1",
                b"osascript",
                b"scptd",
                b"kext",
                b"plugin",
                b"bundle",
                b"xpc",
                b"action",
                b"fish",
                b"rb",
                b"pl",
                b"swift",
                b"webloc",
                b"ipa",
                b"com",
                b"dll",
                b"sys",
                b"msi",
                b"msix",
                b"scr",
                b"bat",
                b"cmd",
                b"js",
                b"jse",
                b"vbs",
                b"vbe",
                b"ps1",
                b"psm1",
                b"hta",
                b"lnk",
                b"url",
                b"reg",
                b"jar",
                b"sh",
                b"bash",
                b"zsh",
                b"command",
                b"scpt",
                b"applescript",
                b"py",
                b"dylib",
                b"pkg",
                b"mpkg",
                b"mobileconfig",
                b"workflow",
                b"so",
            ],
        ) {
            result |= 1;
            if parts.next().is_some()
                && one(
                    inner,
                    &[
                        b"pdf", b"txt", b"jpg", b"jpeg", b"png", b"doc", b"docx", b"xlsx", b"mp4",
                        b"gif", b"csv", b"zip", b"html", b"mov", b"mp3", b"heic", b"rtf",
                    ],
                )
            {
                result |= 8;
            }
        }
        if one(
            ext,
            &[
                b"zip", b"gz", b"tar", b"7z", b"rar", b"bz2", b"xz", b"iso", b"dmg", b"img",
                b"xpi", b"crx", b"3mf", b"pdf", b"eml", b"doc", b"docx", b"docm", b"xls", b"xlsx",
                b"xlsm", b"ppt", b"pptx", b"pptm", b"rtf", b"dotm", b"xltm", b"xlam", b"ppam",
                b"potm", b"cab", b"vhd", b"vhdx",
            ],
        ) {
            result |= 2;
        }
    }
    if file
        .windows(3)
        .any(|v| matches!(v, [0xe2, 0x80, 0xaa..=0xae] | [0xe2, 0x81, 0xa6..=0xa9]))
    {
        result |= 8
    }
    result
}
#[no_mangle]
pub unsafe extern "C" fn klar_guard_flags(p: *const u8, n: usize) -> u32 {
    if p.is_null() || n > 131072 {
        return 0;
    }
    flags(core::slice::from_raw_parts(p, n))
}
#[test]
fn event_policy() {
    assert_eq!(flags(b"/tmp/photo.JPG.EXE"), 9);
    assert_eq!(flags(br"C:\ProgramData\Startup\a.lnk"), 5);
    assert_eq!(flags(b"/Library/LaunchAgents/x.plist"), 4);
    assert_eq!(flags(b"/Applications/Test.app/Contents/MacOS/Test"), 4);
    assert_eq!(flags(b"test.PPTM"), 2);
    assert_eq!(flags("a\u{202e}fdp".as_bytes()), 8);
    for s in [
        "text.txt",
        "lib.log",
        "/tmp/.Klar-Karantene/file.zip",
        "setup.exe.part",
    ] {
        assert_eq!(flags(s.as_bytes()), 0)
    }
}

// Earlier deadlines for startup changes and active content. A fresh write
// restarts the quiet period. Age ordering limits starvation under heavy load.
#[no_mangle]
pub extern "C" fn klar_guard_delay(flags: u32) -> u32 {
    if flags & 8 != 0 {
        350
    } else if flags & 4 != 0 {
        500
    } else if flags & 1 != 0 {
        800
    } else if flags & 2 != 0 {
        1500
    } else {
        2000
    }
}
#[test]
fn deadline_policy() {
    assert_eq!(klar_guard_delay(flags(b"Report.csv.CPL")), 350);
    assert_eq!(klar_guard_delay(flags(b"/Users/test/.zprofile")), 500);
    assert_eq!(klar_guard_delay(flags(b"script.wsf")), 800);
    assert_eq!(klar_guard_delay(flags(b"data.xlam")), 1500);
    assert_eq!(klar_guard_delay(flags(b"notes.txt")), 2000);
}

// The caller still checks regular-file status, cloud placeholders and access.
// 0 = skip; 16 = ordinary file included by the selected scope.
#[no_mangle]
pub unsafe extern "C" fn klar_watch_policy(p: *const u8, n: usize, include_regular: u32) -> u32 {
    if p.is_null() || n == 0 || n > 131072 {
        return 0;
    }
    let path = core::slice::from_raw_parts(p, n);
    if path.split(|c| *c == 47 || *c == 92).any(|part| {
        one(
            part,
            &[b".Trash", b".Trashes", b"$Recycle.Bin", b".Klar-Karantene"],
        )
    }) {
        return 0;
    }
    let f = flags(path);
    if f == 0 && include_regular != 0 {
        16
    } else {
        f
    }
}

// Restrict concurrency on low-core machines, leave headroom for the UI.
#[no_mangle]
pub extern "C" fn klar_av_parallelism(cores: u32, files: u32) -> u32 {
    cores
        .saturating_sub(2)
        .clamp(2, 8)
        .min(cores.max(1))
        .min(files)
}
#[test]
fn scope_and_capacity() {
    let policy = |path: &[u8], all| unsafe { klar_watch_policy(path.as_ptr(), path.len(), all) };
    assert_eq!(policy(b"/tmp/blob", 1), 16);
    assert_eq!(policy(b"/tmp/blob", 0), 0);
    assert_eq!(policy(b"/tmp/a.exe", 0), 1);
    assert_eq!(policy(br"C:\$Recycle.Bin\test.exe", 1), 0);
    assert_eq!(policy(b"/tmp/.Klar-Karantene/test.zip", 1), 0);
    assert_eq!(klar_av_parallelism(10, 200), 8);
    assert_eq!(klar_av_parallelism(2, 200), 2);
    assert_eq!(klar_av_parallelism(1, 0), 0);
    assert_eq!(klar_av_parallelism(64, 1), 1);
}

// Only ordinary data formats, outside persistence locations. Every file gets
// its own digest and stable-file checks. No reuse of alerts or partial results.
#[no_mangle]
pub unsafe extern "C" fn klar_data_copy(p: *const u8, n: usize) -> u32 {
    if p.is_null() || n == 0 || n > 131072 {
        return 0;
    }
    let path = core::slice::from_raw_parts(p, n);
    let ext = path.rsplit(|c| *c == b'.').next().unwrap_or_default();
    (one(
        ext,
        &[
            b"3mf", b"stl", b"obj", b"png", b"jpg", b"jpeg", b"mp4", b"mov", b"wav",
        ],
    ) && flags(path) & (1 | 4 | 8) == 0) as u32
}
#[test]
fn eligible_copies() {
    let share = |s: &[u8]| unsafe { klar_data_copy(s.as_ptr(), s.len()) };
    assert_eq!(share(b"test.3MF"), 1);
    assert_eq!(share(b"Startup/test.3mf"), 0);
    assert_eq!(share(b"test.3mf.exe"), 0);
}

// Back off failed watcher registrations but drain full queues promptly.
// The delay before a newly written file becomes eligible is independent.
#[no_mangle]
pub extern "C" fn klar_guard_poll(batch: u32, failures: u32) -> u32 {
    if failures != 0 {
        return (1000u32 << (failures - 1).min(5)).min(30_000);
    }
    match batch {
        48.. => 10,
        1.. => 100,
        _ => 350,
    }
}
#[test]
fn bounded_watcher_backoff() {
    assert_eq!(klar_guard_poll(48, 0), 10);
    assert_eq!(klar_guard_poll(0, 0), 350);
    assert_eq!(klar_guard_poll(1, 1), 1000);
    assert_eq!(klar_guard_poll(48, u32::MAX), 30_000);
}

// A directory arrival is not equivalent to individual file events. Expand
// one level at a time, using the same path exclusions as ordinary writes.
#[no_mangle]
pub unsafe extern "C" fn klar_guard_entry(
    path: *const u8,
    len: usize,
    regular: u32,
    directory: u32,
) -> u32 {
    let policy = klar_watch_policy(path, len, regular | directory);
    if directory != 0 && policy != 0 {
        32
    } else {
        policy
    }
}

// Repeated writes may postpone a scan for at most 10s. A stable file is
// still required by the scanner. Later writes queue a fresh check.
#[no_mangle]
pub extern "C" fn klar_guard_deadline(first: u64, now: u64, delay: u32) -> u64 {
    now.saturating_add(delay as u64)
        .min(first.saturating_add(10_000))
}
#[test]
fn directory_scope_and_deadline() {
    let entry = |p: &[u8], d| unsafe { klar_guard_entry(p.as_ptr(), p.len(), 0, d) };
    assert_eq!(entry(b"/tmp/photos", 1), 32);
    assert_eq!(entry(b"/tmp/photos", 0), 0);
    assert_eq!(entry(b"/tmp/.Trash/sub", 1), 0);
    assert_eq!(entry(br"C:\$Recycle.Bin\sub", 1), 0);
    assert_eq!(entry(b"report.pdf.exe", 0), 9);
    assert_eq!(klar_guard_deadline(100, 101, 350), 451);
    assert_eq!(klar_guard_deadline(100, 10000, 2000), 10100);
    assert_eq!(klar_guard_deadline(u64::MAX, u64::MAX, 100), u64::MAX);
}

// The same upper bound as CL_ENGINE_MAX_FILESIZE. An over-limit file
// is incomplete, never clean, even if it grew after enumeration.
#[no_mangle]
pub extern "C" fn klar_av_size_allowed(size: u64) -> u32 {
    (size <= 400 * 1024 * 1024) as u32
}

// Each queued item must land in exactly one bucket, also after retries.
#[no_mangle]
pub extern "C" fn klar_batch_complete(expected: u32, scanned: u32, reused: u32, errors: u32, links: u32) -> u32 {
    let reported = scanned as u64 + reused as u64 + errors as u64 + links as u64;
    (reported == expected as u64) as u32
}

#[test]
fn every_queued_file_must_be_accounted_for() {
    assert_eq!(klar_batch_complete(4, 1, 1, 1, 1), 1);
    assert_eq!(klar_batch_complete(5, 1, 1, 1, 1), 0);
    assert_eq!(klar_batch_complete(0, u32::MAX, 1, 0, 0), 0);
    assert_eq!(klar_av_size_allowed(400 << 20), 1);
    assert_eq!(klar_av_size_allowed((400 << 20) + 1), 0);
}

// How long until an idle engine should be checked again? Never used on a
// busy worker. Re-evaluate spare memory before extending a warm session.
#[no_mangle]
pub extern "C" fn klar_av_idle_seconds(age: u64, pressure: u32, enabled: u32) -> u32 {
    let limit = match (pressure, enabled) {
        (2, _) => 300,
        // Keep one monitored worker resident while memory is plentiful.
        // Both hosts recheck pressure and monitoring once per minute.
        (0, 1) => return 60,
        _ => 900,
    };
    u64::saturating_sub(limit, age).min(60) as u32
}

#[test]
fn warm_engine_expires_under_pressure_or_when_monitoring_stops() {
    assert_eq!(klar_av_idle_seconds(900, 0, 1), 60);
    assert_eq!(klar_av_idle_seconds(900, 0, 0), 0);
    assert_eq!(klar_av_idle_seconds(899, 1, 1), 1);
    assert_eq!(klar_av_idle_seconds(900, 1, 1), 0);
    assert_eq!(klar_av_idle_seconds(300, 2, 1), 0);
    assert_eq!(klar_av_idle_seconds(3600, 0, 1), 60);
    assert_eq!(klar_av_idle_seconds(7200, 0, 0), 0);
    assert_eq!(klar_av_idle_seconds(7200, 1, 1), 0);
    assert_eq!(klar_av_idle_seconds(u64::MAX, 0, 1), 60);
}

// Only for live batches of individual files, never for directory requests.
// Link substitutions and missing replies must not be reported as clean.
#[no_mangle]
pub extern "C" fn klar_live_incomplete(expected: u64, scanned: u64, reused: u64, errors: u64, links: u64) -> u64 {
    let Some(done) = scanned.checked_add(reused) else { return expected.max(1) };
    let missed = errors.saturating_add(links);
    if done > expected || missed > expected - done {
        return expected.max(1);
    }
    expected - done
}

#[test]
fn live_coverage_needs_an_answer_per_file() {
    assert_eq!(klar_live_incomplete(48, 3, 45, 0, 0), 0);
    assert_eq!(klar_live_incomplete(3, 1, 1, 0, 0), 1);
    assert_eq!(klar_live_incomplete(3, 1, 0, 1, 1), 2);
    assert_eq!(klar_live_incomplete(2, 2, 0, 0, 1), 2);
    assert_eq!(klar_live_incomplete(2, u64::MAX, 1, 0, 0), 2);
    assert_eq!(klar_live_incomplete(0, 0, 0, 0, 0), 0);
}

// Only one idle worker gets extended retention. When both are alive the live
// monitor wins. A worker that is still loading is not idle yet, but a stalled
// speculative preload must not keep resources indefinitely. Busy requests
// never invoke this policy (hosts must hold the worker gate).
#[no_mangle]
pub extern "C" fn klar_av_retention(
    age: u64, pressure: u32, monitoring: u32, live: u32, workers: u32, ready: u32,
) -> u32 {
    if ready == 0 {
        let budget = if pressure >= 2 { 300 } else { 900 };
        return u64::saturating_sub(budget, age).min(60) as u32;
    }
    // A ready manual spare is cheap to discard once the live worker
    // exists. Neither host calls this function during an active request.
    if workers > 1 && live == 0 {
        return 60u64.saturating_sub(age) as u32;
    }
    if pressure >= 2 {
        return 60u64.saturating_sub(age) as u32;
    }
    let retain = monitoring == 1 && (live == 1 || workers == 1);
    klar_av_idle_seconds(age, pressure, retain as u32)
}

#[no_mangle]
pub extern "C" fn klar_av_windows_pressure(load: u32) -> u32 {
    match load {
        0..=74 => 0,
        94..=100 => 2,
        _ => 1, // includes missing information
    }
}

#[test]
fn only_one_warm_engine_and_bounded_preload() {
    assert_eq!(klar_av_retention(60,0,1,0,2,1),0);
    assert_eq!(klar_av_retention(60,0,1,1,2,1),60);
    assert_eq!(klar_av_retention(60,2,1,1,1,1),0);
    assert_ne!(klar_av_retention(60,2,1,1,1,0),0);
    assert_eq!(klar_av_retention(900,0,1,0,1,1),60);
    assert_eq!(klar_av_retention(900,0,1,0,2,1),0);
    assert_eq!(klar_av_retention(900,0,1,1,2,1),60);
    assert_eq!(klar_av_retention(900,0,1,1,1,0),0);
    assert_eq!(klar_av_retention(300,2,1,1,1,0),0);
    assert_eq!(klar_av_windows_pressure(74),0);
    assert_eq!(klar_av_windows_pressure(75),1);
    assert_eq!(klar_av_windows_pressure(94),2);
    assert_eq!(klar_av_windows_pressure(u32::MAX),1);
}

// Defender events are observations, never authorization to delete a file.
#[no_mangle]
pub extern "C" fn klar_defender_event(id: u32) -> u32 {
    match id {
        1116 => 1, // detection
        1117 => 2, // action taken
        1118 | 1119 => 3, // action failed
        1121 => 4, // Defender ASR block
        1122 => 5, // audit only
        1129 => 6, // user override in warn mode
        _ => 0,
    }
}

// Unknown fields must never produce a positive status. AMRunningMode must
// also be Normal; passive Defender is not the system's active antivirus.
#[no_mangle]
pub unsafe extern "C" fn klar_defender_state(flags: *const u8, len: usize) -> u32 {
    if len != 4 || flags.is_null() { return 0; }
    match core::slice::from_raw_parts(flags, len) {
        b"1111" => 1,
        x if x.iter().all(|c|matches!(c,b'0'|b'1'|b'?')) && x.contains(&b'0') => 2,
        _ => 0,
    }
}

#[test]
fn defender_requires_active_mode() {
    unsafe {
        for (state, expected) in [("1111",1),("1110",2),("0???",2),("111?",0),("111",0),("x000",0)] {
            assert_eq!(klar_defender_state(state.as_ptr(),state.len()),expected);
        }
    }
    assert_eq!(klar_defender_event(1116),1);
    assert_eq!(klar_defender_event(1117),2);
    assert_eq!(klar_defender_event(1119),3);
    assert_eq!(klar_defender_event(1121),4);
    assert_eq!(klar_defender_event(1122),5);
    assert_eq!(klar_defender_event(1129),6);
    assert_eq!(klar_defender_event(0),0);
}

// A zero wait means park until the filesystem or a volume refresh signals.
// While the queue has entries keep the previous responsiveness ceiling,
// shortening the pause if a pending item is about to become due.
#[no_mangle]
pub extern "C" fn klar_guard_wait(batch: u32, failures: u32, pending: u32, due_ms: u64) -> u32 {
    if failures != 0 { return klar_guard_poll(batch, failures); }
    if pending == 0 { return 0; }
    if due_ms == 0 { return 10; }
    due_ms.min(klar_guard_poll(batch, 0) as u64) as u32
}

#[test]
fn sleep_until_event_without_delaying_retries() {
    assert_eq!(klar_guard_wait(48, 0, 0, 0), 0);
    assert_eq!(klar_guard_wait(0, 1, 0, 0), 1000);
    assert_eq!(klar_guard_wait(0, 0, 1, 30), 30);
    assert_eq!(klar_guard_wait(0, 0, 10, u64::MAX), 350);
    assert_eq!(klar_guard_wait(48, 0, 48, 0), 10);
}

// Never change file selection, parser limits or the database. The caller
// schedules all work on fewer threads when the OS is short of memory.
#[no_mangle]
pub extern "C" fn klar_av_limit_workers(requested:u32, pressure:u32) -> u32 {
    requested.min(match pressure { 0=>8, 2=>1, _=>2 })
}

#[cfg(target_os="macos")]
#[no_mangle]
pub extern "C" fn klar_av_mac_pressure()->u32 {
    use std::ffi::{c_char,c_void};
    extern "C" {
        fn sysctlbyname(key:*const c_char,out:*mut c_void,size:*mut usize,
                        input:*mut c_void,len:usize)->i32;
    }
    let mut value=0i32;
    let mut size=std::mem::size_of_val(&value);
    let rc=unsafe {sysctlbyname(b"kern.memorystatus_vm_pressure_level\0".as_ptr().cast(),
        (&mut value as *mut i32).cast(), &mut size, std::ptr::null_mut(),0)};
    match (rc,size,value) { (0,4,1)=>0, (0,4,4)=>2, _=>1 }
}

#[test]
fn pressure_limits_concurrency_not_coverage(){
    for n in 1..=8 {
        assert_eq!(klar_av_limit_workers(n,0),n);
        assert_eq!(klar_av_limit_workers(n,1),n.min(2));
        assert_eq!(klar_av_limit_workers(n,2),1);
        assert!(klar_av_limit_workers(n,99)>0);
    }
    assert_eq!(klar_av_limit_workers(0,2),0);
}

// Only speculative starts are pressure-gated. A live monitor must remain
// available, and a direct scan never consults this gate.
#[no_mangle]
pub extern "C" fn klar_av_preload(pressure: u32, monitoring: u32) -> u32 {
    u32::from(monitoring == 1 || pressure == 0)
}

// A diagnostic that merely contains the marker must not imply readiness.
// Both hosts pass a complete line without its newline. 0 = loading,
// 1 = compiling, 2 = ready. Delayed diagnostics cannot regress a phase.
#[no_mangle]
pub unsafe extern "C" fn klar_av_phase(current: u32, ptr: *const u8, len: usize) -> u32 {
    if current >= 2 || ptr.is_null() || len == 0 || len > 32 {
        return current;
    }
    let line = core::slice::from_raw_parts(ptr, len);
    match line.strip_suffix(b"\r").unwrap_or(line) {
        b"KLAR_AV_READY" => 2,
        b"KLAR_AV_COMPILING" => 1,
        _ => current,
    }
}

#[test]
fn startup_signals_and_pressure() {
    let phase = |prior, line: &[u8]| unsafe { klar_av_phase(prior, line.as_ptr(), line.len()) };
    assert_eq!(phase(0, b"KLAR_AV_COMPILING"), 1);
    assert_eq!(phase(1, b"warning: KLAR_AV_READY"), 1);
    assert_eq!(phase(1, b"KLAR_AV_REA"), 1);
    assert_eq!(phase(1, b"KLAR_AV_READY\r"), 2);
    assert_eq!(phase(2, b"KLAR_AV_COMPILING"), 2);
    assert_eq!(phase(0, b"KLAR_AV_READY"), 2);
    for pressure in [0, 1, 2, u32::MAX] {
        assert_eq!(klar_av_preload(pressure, 1), 1);
        assert_eq!(klar_av_preload(pressure, 0), u32::from(pressure == 0));
    }
}

// Bit 0 is independent of coverage. A partial scan must still alert on
// confirmed findings. Bit 1 means incomplete, bit 2 inconsistent counters.
#[no_mangle]
pub extern "C" fn klar_live_outcome(expected: u64, scanned: u64, reused: u64,
    errors: u64, links: u64, findings: u64) -> u32 {
    let found = u32::from(findings != 0);
    let total = scanned.checked_add(reused)
        .and_then(|n| n.checked_add(errors))
        .and_then(|n| n.checked_add(links));
    if total != Some(expected) || findings > scanned {
        return found | 6;
    }
    found | if errors != 0 || links != 0 { 2 } else { 0 }
}

#[test]
fn live_alerts_survive_missing_and_inconsistent_replies() {
    assert_eq!(klar_live_outcome(0,0,0,0,0,0),0);
    assert_eq!(klar_live_outcome(2,1,1,0,0,1),1);
    assert_eq!(klar_live_outcome(2,1,0,0,1,0),2);
    assert_eq!(klar_live_outcome(2,1,0,1,0,1),3);
    assert_eq!(klar_live_outcome(2,1,0,0,0,1),7);
    assert_eq!(klar_live_outcome(1,0,1,0,0,1),7);
    assert_eq!(klar_live_outcome(1,u64::MAX,2,0,0,0),6);
}
