#[allow(dead_code)]
mod transport;
#[path = "verdict.rs"]
mod verdict;
use std::{
    ffi::{c_char, CStr},
    fs::{self, File},
    os::{
        fd::{AsRawFd, OwnedFd},
        unix::{ffi::OsStrExt, fs::MetadataExt, net::UnixStream},
    },
    process::{Command, Stdio},
    sync::OnceLock,
};
static CONTROL: OnceLock<UnixStream> = OnceLock::new();
unsafe extern "C" fn scan(fd: i32, name: *const c_char) -> i32 {
    transport::request(CONTROL.get().unwrap(), fd, CStr::from_ptr(name)).unwrap_or(3)
}
fn check(path: &str) -> i32 {
    let file = fs::canonicalize(path).unwrap();
    let stat = file.metadata().unwrap();
    let stamp = [
        stat.dev(),
        stat.ino(),
        stat.len(),
        stat.ctime() as u64,
        stat.ctime_nsec() as u64,
    ];
    let bytes = file.as_os_str().as_bytes();
    unsafe { verdict::inspect::klar_exec_inspect(bytes.as_ptr(), bytes.len(), &stamp, Some(scan)) }
}
fn main() {
    let (client, server) = UnixStream::pair().unwrap();
    let mut child = Command::new("./fdworker")
        .arg(std::env::args().nth(1).unwrap())
        .stdin(Stdio::from(OwnedFd::from(server)))
        .spawn()
        .unwrap();
    transport::ready(&client).unwrap();
    CONTROL.set(client).unwrap();
    fs::write("clean", b"plain").unwrap();
    std::thread::scope(|s| {
        for _ in 0..4 {
            s.spawn(|| {
                for _ in 0..50 {
                    assert_eq!(check("clean"), 0);
                    assert_eq!(check("sample.zip"), 1);
                }
            });
        }
    });
    let file = File::open("sample.zip").unwrap();
    fs::rename("sample.zip", "moved").unwrap();
    fs::copy("clean", "sample.zip").unwrap();
    assert_eq!(
        unsafe { scan(file.as_raw_fd(), c"/sample.zip".as_ptr()) },
        1
    );
    assert_eq!(check("sample.zip"), 0);
    fs::write("testdb/local.ndb", b"changed").unwrap();
    assert!(!matches!(check("clean"), 0 | 1));
    CONTROL
        .get()
        .unwrap()
        .shutdown(std::net::Shutdown::Both)
        .unwrap();
    assert!(child.wait().unwrap().success());
    assert!(!matches!(check("clean"), 0 | 1));
    println!(
        "OK descriptor transport, concurrent scans, renamed archive, stale database and disconnect"
    );
}
