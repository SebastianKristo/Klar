// Only the trusted host may supply this private socketpair endpoint.
// Never accept a socket path, PID or descriptor from a GUI request.
#[allow(dead_code)]
#[path = "transport.rs"]
mod transport;
use std::{
    ffi::{c_char, CStr},
    os::{fd::BorrowedFd, unix::net::UnixStream},
    sync::{Arc, RwLock},
};

static ACTIVE: RwLock<Option<Arc<UnixStream>>> = RwLock::new(None);

// Called on a management thread before subscription and on engine rotation.
// Do not hold the lock while the new database loads. Existing requests retain
// their own references to the old engine until they have a reply or time out.
#[no_mangle]
pub unsafe extern "C" fn klar_engine_connect(fd: i32) -> bool {
    if fd < 0 {
        return false;
    }
    let Ok(owned) = BorrowedFd::borrow_raw(fd).try_clone_to_owned() else {
        return false;
    };
    let channel = UnixStream::from(owned);
    if channel.peer_addr().is_err() || transport::ready(&channel).is_err() {
        return false;
    }
    let Ok(mut active) = ACTIVE.write() else {
        return false;
    };
    *active = Some(Arc::new(channel));
    true
}

#[no_mangle]
pub extern "C" fn klar_engine_disconnect() {
    if let Ok(mut active) = ACTIVE.write() {
        active.take();
    }
}

#[no_mangle]
pub unsafe extern "C" fn klar_engine_inspect(fd: i32, name: *const c_char) -> i32 {
    if fd < 0 || name.is_null() {
        return 3;
    }
    let Some(channel) = ACTIVE.read().ok().and_then(|slot| slot.clone()) else {
        return 3;
    };
    transport::request(&channel, fd, CStr::from_ptr(name)).unwrap_or(3)
}
