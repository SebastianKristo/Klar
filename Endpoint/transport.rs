// One inherited, private control socket. Each inspection gets a fresh
// reply stream, so a late response cannot be consumed by a later request.
use std::{
    ffi::{c_char, CStr, CString},
    fs::File,
    io::{self, Read, Write},
    os::{
        fd::{AsRawFd, FromRawFd},
        unix::net::UnixStream,
    },
    time::Duration,
};
extern "C" {
    fn klar_rights(channel: i32, fds: *mut i32, sending: i32) -> i32;
}
const WAIT: Duration = Duration::from_millis(700);
type Scan = unsafe extern "C" fn(i32, *const c_char) -> i32;

pub fn request(channel: &UnixStream, file: i32, name: &CStr) -> io::Result<i32> {
    let path = name.to_bytes();
    if !path.starts_with(b"/") || path.len() > 4096 {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    let (mut local, remote) = UnixStream::pair()?;
    local.set_read_timeout(Some(WAIT))?;
    local.set_write_timeout(Some(WAIT))?;
    local.write_all(&(path.len() as u16).to_be_bytes())?;
    local.write_all(path)?;
    let mut pair = [file, remote.as_raw_fd()];
    if unsafe { klar_rights(channel.as_raw_fd(), pair.as_mut_ptr(), 1) } != 1 {
        return Err(io::Error::last_os_error());
    }
    let mut answer = [3];
    // Keep the transferred endpoint alive until the receiver has used it.
    local.read_exact(&mut answer)?;
    drop(remote);
    Ok(match answer[0] {
        0 => 0,
        1 => 1,
        _ => 3,
    })
}

fn inspect(file: File, mut reply: UnixStream, scan: Scan) -> io::Result<()> {
    reply.set_read_timeout(Some(WAIT))?;
    reply.set_write_timeout(Some(WAIT))?;
    let mut size = [0; 2];
    reply.read_exact(&mut size)?;
    let len = u16::from_be_bytes(size) as usize;
    if !(1..=4096).contains(&len) || !file.metadata()?.is_file() {
        return Ok(());
    }
    let mut path = vec![0; len];
    reply.read_exact(&mut path)?;
    if path[0] != b'/' {
        return Ok(());
    }
    let name = CString::new(path)?;
    let status = unsafe { scan(file.as_raw_fd(), name.as_ptr()) };
    reply.write_all(&[match status {
        0 => 0,
        1 => 1,
        _ => 3,
    }])
}

pub fn ready(mut channel: &UnixStream) -> io::Result<()> {
    channel.set_write_timeout(Some(Duration::from_millis(25)))?;
    channel.set_read_timeout(Some(Duration::from_secs(180)))?;
    let mut tag = [0; 1];
    channel.read_exact(&mut tag)?;
    if tag != [b'R'] {
        return Err(io::ErrorKind::InvalidData.into());
    }
    Ok(())
}

pub fn serve(mut channel: UnixStream, scan: Scan) -> io::Result<()> {
    channel.peer_addr()?;
    channel.write_all(b"R")?;
    let receive = std::sync::Mutex::new(());
    std::thread::scope(|scope| {
        let mut threads = Vec::new();
        for _ in 0..4 {
            threads.push(scope.spawn(|| loop {
                let mut pair = [-1; 2];
                let guard = receive.lock().unwrap();
                let result = unsafe { klar_rights(channel.as_raw_fd(), pair.as_mut_ptr(), 0) };
                drop(guard);
                match result {
                    0 => break Ok::<(), io::Error>(()),
                    1 => {
                        let (file, reply) = unsafe {
                            (File::from_raw_fd(pair[0]), UnixStream::from_raw_fd(pair[1]))
                        };
                        let _ = inspect(file, reply, scan);
                    }
                    _ => {
                        let _ = channel.shutdown(std::net::Shutdown::Both);
                        break Err(io::ErrorKind::InvalidData.into());
                    }
                }
            }));
        }
        for thread in threads {
            thread.join().unwrap()?
        }
        Ok(())
    })
}
