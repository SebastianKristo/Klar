// KlarFan runs only during a user-approved session. No installation or system service.
#[cfg(not(test))]
mod smc;
#[cfg(test)]
#[path = "../Tests/fan_session.rs"]
mod smc;
use smc::Smc;
use std::{
    io::{Read, Write},
    os::unix::net::UnixStream,
    time::{Duration, Instant},
};
trait Controller {
    fn automatic(&self, i: u8) -> bool;
    fn apply(&self, i: u8, target: f32) -> bool;
}
impl Controller for Smc {
    fn automatic(&self, i: u8) -> bool {
        self.mode(i) == Some(0.) || self.manual(i, false)
    }
    fn apply(&self, i: u8, target: f32) -> bool {
        (self.mode(i) == Some(1.) || self.manual(i, true))
            && self.target(i, target)
            && self.mode(i) == Some(1.)
    }
}
struct Guard<'a, T: Controller> {
    device: &'a T,
    count: u8,
    armed: bool,
}
impl<T: Controller> Guard<'_, T> {
    fn reset(&mut self) -> bool {
        for _ in 0..3 {
            let mut ok = true;
            for i in 0..self.count {
                ok &= self.device.automatic(i)
            }
            if ok {
                self.armed = false;
                return true;
            }
            std::thread::sleep(Duration::from_millis(60))
        }
        false
    }
    fn set(&mut self, values: &[f32]) -> bool {
        self.armed = true;
        for (i, v) in values.iter().enumerate() {
            if !self.device.apply(i as u8, *v) {
                self.reset();
                return false;
            }
        }
        true
    }
}
impl<T: Controller> Drop for Guard<'_, T> {
    fn drop(&mut self) {
        if self.armed {
            self.reset();
        }
    }
}
mod fan_policy;
use fan_policy::desired_speed as speed;
fn serve(s: &Smc, stream: &mut UnixStream, count: u8) -> Result<(), ()> {
    let mut guard = Guard {
        device: s,
        count,
        armed: false,
    };
    let start = Instant::now();
    let mut last = start;
    let mut baseline = [0.; 2];
    let mut prior = None;
    let mut idle_since = None;
    loop {
        let mut b = [0u8];
        stream.read_exact(&mut b).map_err(|_| ())?;
        let (profile, heat) = (b[0] & 15, b[0] >> 4);
        if profile == 0
            || start.elapsed() >= Duration::from_secs(900)
            || last.elapsed() > Duration::from_secs(5)
        {
            if (guard.armed || prior.is_none() && idle_since.is_none()) && !guard.reset() {
                return Err(());
            }
            let _ = stream.write_all(&[0]);
            return Ok(());
        }
        last = Instant::now();
        // Auto immediately returns ownership to macOS. Keep the authenticated
        // connection idle for up to a minute to permit quick profile changes.
        if profile == 3 && heat <= 3 {
            if guard.armed && !guard.reset() {
                return Err(());
            }
            prior = None;
            let idle = idle_since.get_or_insert_with(Instant::now);
            if idle.elapsed() >= Duration::from_secs(60) {
                stream.write_all(&[0]).map_err(|_| ())?;
                return Ok(());
            }
            stream.write_all(&[3]).map_err(|_| ())?;
            continue;
        }
        idle_since = None;
        if profile > 2 || heat > 3 {
            return Err(());
        }
        let mut values = Vec::new();
        for i in 0..count {
            let (min, max) = s.bounds(i).ok_or(())?;
            let current = s.value(i, b"Tg").ok_or(())?;
            if prior.is_none() {
                if s.mode(i) != Some(0.) {
                    return Err(());
                }
                baseline[i as usize] = current.max(s.value(i, b"Ac").ok_or(())?);
            } else if s.mode(i) != Some(1.) {
                return Err(());
            }
            let rpm = speed(profile, heat, min, max, baseline[i as usize]).ok_or(())?;
            if prior == Some(b[0]) && (current - rpm).abs() > 2. {
                return Err(());
            }
            values.push(rpm);
        }
        if prior != Some(b[0]) && !guard.set(&values) {
            return Err(());
        }
        prior = Some(b[0]);
        stream.write_all(&[profile]).map_err(|_| ())?;
    }
}
fn main() {
    let Some(arg) = std::env::args().nth(1) else {
        return;
    };
    let Some(s) = Smc::open() else { return };
    let Some(n) = s.count() else { return };
    if arg == "inspect" {
        for i in 0..n {
            println!(
                "Fan {i}: {:?} mode {:?} rpm {:?} target {:?}",
                s.bounds(i),
                s.mode(i),
                s.value(i, b"Ac"),
                s.value(i, b"Tg")
            )
        }
        return;
    }
    if arg.len() != 32 || !arg.bytes().all(|c| c.is_ascii_hexdigit()) {
        return;
    }
    let Ok(mut stream) = UnixStream::connect(format!("/private/tmp/klar-{arg}/fan")) else {
        return;
    };
    if stream
        .set_read_timeout(Some(Duration::from_secs(4)))
        .is_err()
        || stream
            .set_write_timeout(Some(Duration::from_secs(2)))
            .is_err()
    {
        return;
    }
    if serve(&s, &mut stream, n).is_err() {
        let _ = stream.write_all(&[255]);
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::Cell;
    struct Mock(Cell<u8>, bool);
    impl Controller for Mock {
        fn automatic(&self, i: u8) -> bool {
            self.0.set(self.0.get() | (1 << i));
            true
        }
        fn apply(&self, i: u8, _: f32) -> bool {
            i == 0 || self.1
        }
    }
    #[test]
    fn limits() {
        assert_eq!(speed(1, 0, 2317., 6550., 1000.), Some(2620.));
        assert_eq!(speed(1, 0, 2317., 6550., 6111.), Some(6111.));
        assert_eq!(speed(1, 2, 2317., 6550., 0.), Some(6550.));
        assert_eq!(speed(2, 0, 2317., 6550., 0.), Some(6550.));
        assert_eq!(speed(3, 0, 2317., 6550., 0.), None);
    }
    #[test]
    fn rollback() {
        for success in [false, true] {
            let device = Mock(Cell::new(0), success);
            {
                let mut guard = Guard {
                    device: &device,
                    count: 2,
                    armed: false,
                };
                assert_eq!(guard.set(&[4500., 4300.]), success);
                assert_eq!(device.0.get(), if success { 0 } else { 3 });
            }
            assert_eq!(device.0.get(), 3);
        }
    }
}
