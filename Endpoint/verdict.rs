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
