#[cfg(klar_endpoint_bridge)]
mod bridge;
#[path = "inspect.rs"]
pub mod inspect;
// Mach timebase ticks to nanoseconds. Leave 100 ms for the ES reply.
#[no_mangle]
pub extern "C" fn klar_budget_ns(now: u64, deadline: u64, numer: u32, denom: u32) -> u64 {
    if denom == 0 {
        return 0;
    }
    let ns = u128::from(deadline.saturating_sub(now)) * u128::from(numer) / u128::from(denom);
    ns.saturating_sub(100_000_000).min(750_000_000) as u64
}

// The host must supply identities from the verified scanner descriptor, never
// reopen a path after the verdict. Entries expire and do not survive exit.
use std::{
    collections::HashMap,
    sync::{LazyLock, Mutex},
    time::{Duration, Instant},
};
type Identity = [u64; 5]; // device, inode, length, ctime seconds, ctime nanos
const TTL: Duration = Duration::from_secs(900);
const LIMIT: usize = 4096;
static BAD: LazyLock<Mutex<HashMap<Identity, Instant>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

#[no_mangle]
pub unsafe extern "C" fn klar_verdict(stamp: *const Identity, status: i32) -> bool {
    let Some(key) = stamp.as_ref() else {
        return false;
    };
    let Ok(mut bad) = BAD.lock() else {
        return false;
    };
    if status == 0 {
        bad.remove(key);
        return true;
    }
    if status != 1 {
        return false;
    }
    if bad.len() >= LIMIT {
        bad.retain(|_, t| t.elapsed() < TTL);
        if bad.len() >= LIMIT && !bad.contains_key(key) {
            return false;
        }
    }
    bad.insert(*key, Instant::now());
    true
}

// No file I/O, IPC or scanning on the deadline-sensitive authorization path.
#[no_mangle]
pub unsafe extern "C" fn klar_deny_exec(stamp: *const Identity) -> bool {
    let Some(key) = stamp.as_ref() else {
        return false;
    };
    BAD.try_lock()
        .is_ok_and(|bad| bad.get(key).is_some_and(|when| when.elapsed() < TTL))
}

#[test]
fn only_confirmed_unchanged_and_recent() {
    unsafe {
        let file = [1, 2, 3, 4, 5];
        assert!(!klar_verdict(&file, 3));
        assert!(!klar_deny_exec(&file));
        assert!(klar_verdict(&file, 1));
        assert!(klar_deny_exec(&file));
        for i in 0..5 {
            let mut changed = file;
            changed[i] += 1;
            assert!(!klar_deny_exec(&changed));
        }
        BAD.lock().unwrap().insert(file, Instant::now() - TTL);
        assert!(!klar_deny_exec(&file));
        assert!(klar_verdict(&file, 1));
        assert!(klar_verdict(&file, 0));
        assert!(!klar_deny_exec(&file));
    }
}

// A script and its interpreter share one authorization deadline. The
// transition that claims the response wins even when the timer races it.
// Low two bits count pending results. Bit 2 records an incomplete scan.
use std::sync::atomic::{AtomicU32, Ordering};
const INCOMPLETE: u32 = 4;
const ANSWERED: u32 = 8;

fn resolve(state: &AtomicU32, code: i32, timeout: bool) -> i32 {
    let mut old = state.load(Ordering::Acquire);
    loop {
        if old & ANSWERED != 0 || old & 3 == 0 {
            return -1;
        }
        let mut next = old - 1;
        if code != 0 {
            next |= INCOMPLETE;
        }
        let decision = if timeout {
            3
        } else if code == 1 {
            1
        } else if next & 3 != 0 {
            -1
        } else if next & INCOMPLETE != 0 {
            3
        } else {
            0
        };
        if decision >= 0 {
            next = ANSWERED;
        }
        match state.compare_exchange_weak(old, next, Ordering::AcqRel, Ordering::Acquire) {
            Ok(_) => return decision,
            Err(actual) => old = actual,
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn klar_exec_result(state: *mut u32, code: i32, timeout: bool) -> i32 {
    if state.is_null() {
        return -1;
    }
    resolve(AtomicU32::from_ptr(state), code, timeout)
}

#[test]
fn both_files_required_for_clean_exec() {
    for (a, b, expected) in [
        (0, 0, 0),
        (0, 3, 3),
        (3, 0, 3),
        (3, 1, 1),
        (0, 1, 1),
        (42, 0, 3),
    ] {
        let s = AtomicU32::new(2);
        assert_eq!(resolve(&s, a, false), -1);
        assert_eq!(resolve(&s, b, false), expected);
        assert_eq!(resolve(&s, 3, true), -1);
    }
    let s = AtomicU32::new(2);
    assert_eq!(resolve(&s, 1, false), 1);
    assert_eq!(resolve(&s, 0, false), -1);
    let s = AtomicU32::new(1);
    assert_eq!(resolve(&s, 3, true), 3);
    assert_eq!(resolve(&s, 1, false), -1);
}
