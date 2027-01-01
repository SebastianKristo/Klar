// Built separately from the UI worker. The entitled host must supply a
// trusted descriptor scanner (e.g. via authenticated IPC) for production.
use super::*;
use std::sync::OnceLock;
type Generation = Vec<(PathBuf, [u64; 5])>;
static SCANNER: OnceLock<(&'static Engine, PathBuf, Generation)> = OnceLock::new();

pub fn attach(engine: &'static Engine, db: PathBuf, generation: Generation) -> io::Result<()> {
    SCANNER
        .set((engine, db, generation))
        .map_err(|_| io::ErrorKind::AlreadyExists.into())
}

// Offline integration runs with the invoking user's privileges only.
// Do not load an arbitrary library or scan untrusted inputs as root.
pub unsafe extern "C" fn scan_fd(fd: i32, name: *const c_char) -> i32 {
    let Some((engine, db, generation)) = SCANNER.get() else {
        return 3;
    };
    let current = || db_stamp(db).is_ok_and(|snapshot| snapshot == *generation);
    if fd < 0 || name.is_null() || !current() {
        return 3;
    }
    let mut virus = ptr::null();
    let status = (engine.scan)(
        fd,
        name,
        &mut virus,
        ptr::null_mut(),
        engine.engine,
        av::options().as_mut_ptr(),
    );
    if !current() {
        return 3;
    }
    av::verdict(status, virus)
}
