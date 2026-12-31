use std::{
    fs,
    io::{Read, Write},
    os::{
        fd::AsRawFd,
        unix::{fs::DirBuilderExt, net::UnixListener},
    },
    process::{Command, Stdio},
    sync::atomic::{AtomicU32, Ordering::SeqCst},
    thread::sleep,
    time::{Duration, Instant},
};
static ORDER: AtomicU32 = AtomicU32::new(0);
static STATUS: AtomicU32 = AtomicU32::new(0);
const HELPER: &str = "/Applications/Klar.app/Contents/MacOS/KlarFan";
extern "C" {
    fn getpeereid(fd: i32, uid: *mut u32, gid: *mut u32) -> i32;
    fn arc4random_buf(p: *mut u8, n: usize);
}
struct Folder(String);
impl Drop for Folder {
    fn drop(&mut self) {
        let _ = fs::remove_file(format!("{}/fan", self.0));
        let _ = fs::remove_dir(&self.0);
    }
}
#[no_mangle]
pub extern "C" fn klar_fan_order(profile: u32, thermal: u32) -> u32 {
    let order = profile.min(3) | (thermal.min(3) << 4);
    let _ = ORDER.try_update(SeqCst, SeqCst, |n| {
        Some((n.wrapping_add(256) & !255) | order)
    });
    STATUS.load(SeqCst)
}
#[no_mangle]
pub extern "C" fn klar_fan_session() -> i32 {
    STATUS.store(0, SeqCst);
    let result = session().unwrap_or(3);
    STATUS.store(0, SeqCst);
    result
}
fn session() -> Option<i32> {
    let mut nonce = [0u8; 16];
    unsafe { arc4random_buf(nonce.as_mut_ptr(), 16) }
    let nonce = format!("{:032x}", u128::from_le_bytes(nonce));
    let path = format!("/private/tmp/klar-{nonce}");
    fs::DirBuilder::new().mode(0o700).create(&path).ok()?;
    let folder = Folder(path);
    let server = UnixListener::bind(format!("{}/fan", folder.0)).ok()?;
    server.set_nonblocking(true).ok()?;
    let hash = option_env!("KLAR_FAN_HASH")?;
    if hash.len() != 64 || !hash.bytes().all(|v| v.is_ascii_hexdigit()) {
        return None;
    }
    let digest = Command::new("/usr/bin/openssl")
        .args(["dgst", "-sha256", "-r", HELPER])
        .output()
        .ok()?;
    if !digest.status.success()
        || String::from_utf8_lossy(&digest.stdout)
            .split_whitespace()
            .next()
            != Some(hash)
    {
        return Some(4);
    }
    let script = format!(
        r#"do shell script "test $(/usr/bin/openssl dgst -sha256 -r {HELPER} | /usr/bin/cut -d ' ' -f 1) = {hash} && exec {HELPER} {nonce}" with administrator privileges"#
    );
    let mut child = Command::new("/usr/bin/osascript")
        .args(["-e", &script])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
        .ok()?;
    let begin = Instant::now();
    let mut socket = loop {
        if let Ok((peer, _)) = server.accept() {
            let (mut uid, mut gid) = (u32::MAX, u32::MAX);
            if unsafe { getpeereid(peer.as_raw_fd(), &mut uid, &mut gid) } == 0 && uid == 0 {
                break peer;
            }
        }
        if child.try_wait().ok()?.is_some() {
            let result = child.wait_with_output().ok()?;
            let error = String::from_utf8_lossy(&result.stderr);
            return Some(if error.contains("-128") || error.contains("-60005") {
                1
            } else {
                5
            });
        }
        if begin.elapsed() > Duration::from_secs(90) {
            let _ = child.kill();
            let _ = child.wait();
            return Some(1);
        }
        sleep(Duration::from_millis(100))
    };
    drop(server);
    drop(folder);
    std::thread::spawn(move || {
        let _ = child.wait();
    });
    socket.set_read_timeout(Some(Duration::from_secs(3))).ok()?;
    socket
        .set_write_timeout(Some(Duration::from_secs(2)))
        .ok()?;
    let mut previous = ORDER.load(SeqCst);
    let mut pulse = Instant::now();
    loop {
        let n = ORDER.load(SeqCst);
        if n != previous {
            pulse = Instant::now();
            previous = n
        }
        let command = if pulse.elapsed() > Duration::from_secs(3) {
            0
        } else {
            n as u8
        };
        socket.write_all(&[command]).ok()?;
        let mut reply = [0u8];
        socket.read_exact(&mut reply).ok()?;
        match reply[0] {
            0 => return Some(0),
            1 | 2 | 3 => STATUS.store(reply[0] as u32, SeqCst),
            _ => return Some(2),
        }
        sleep(Duration::from_millis(400))
    }
}
