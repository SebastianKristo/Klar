// Apple Silicon, AppleSMC user client selector 2. Reject unknown layouts.
use std::ffi::{c_char, c_void};
#[link(name = "IOKit", kind = "framework")]
extern "C" {
    fn IOServiceMatching(name: *const c_char) -> *mut c_void;
    fn IOServiceGetMatchingService(port: u32, dict: *mut c_void) -> u32;
    fn IOServiceOpen(service: u32, task: u32, kind: u32, out: *mut u32) -> i32;
    fn IOObjectRelease(obj: u32) -> i32;
    fn IOServiceClose(conn: u32) -> i32;
    fn IOConnectCallStructMethod(
        conn: u32,
        index: u32,
        input: *const Packet,
        size: usize,
        output: *mut Packet,
        len: *mut usize,
    ) -> i32;
    static mach_task_self_: u32;
}
#[derive(Default)]
#[repr(C)]
struct Packet {
    key: u32,
    version: [u8; 8],
    limits: [u32; 4],
    size: u32,
    kind: u32,
    flags: [u8; 4],
    result: u8,
    status: u8,
    cmd: u8,
    pad: u8,
    data: u32,
    bytes: [u8; 32],
}
const _: () = assert!(std::mem::size_of::<Packet>() == 80);
type Key = [u8; 4];
const FLOAT: u32 = u32::from_be_bytes(*b"flt ");
const BYTE: u32 = u32::from_be_bytes(*b"ui8 ");
pub struct Smc(u32);
impl Drop for Smc {
    fn drop(&mut self) {
        unsafe {
            IOServiceClose(self.0);
        }
    }
}
impl Smc {
    pub fn open() -> Option<Self> {
        unsafe {
            let service = IOServiceGetMatchingService(0, IOServiceMatching(c"AppleSMC".as_ptr()));
            if service == 0 {
                return None;
            }
            let mut handle = 0;
            let rc = IOServiceOpen(service, mach_task_self_, 0, &mut handle);
            IOObjectRelease(service);
            (rc == 0).then_some(Self(handle))
        }
    }
    fn call(&self, key: Key, cmd: u8, n: u32, bytes: &[u8]) -> Option<Packet> {
        let mut p = Packet {
            key: u32::from_be_bytes(key),
            cmd,
            size: n,
            ..Default::default()
        };
        p.bytes.get_mut(..bytes.len())?.copy_from_slice(bytes);
        let mut out = Packet::default();
        let mut len = 80;
        let rc = unsafe { IOConnectCallStructMethod(self.0, 2, &p, 80, &mut out, &mut len) };
        (rc == 0 && len == 80 && out.result == 0).then_some(out)
    }
    fn read(&self, key: Key) -> Option<f32> {
        let info = self.call(key, 9, 0, &[])?;
        let (kind, n) = (info.kind, info.size);
        if !matches!((kind, n), (FLOAT, 4) | (BYTE, 1)) {
            return None;
        }
        let data = self.call(key, 5, n, &[])?.bytes;
        let v = if kind == BYTE {
            data[0] as f32
        } else {
            f32::from_le_bytes(data[..4].try_into().ok()?)
        };
        (0.0..=30000.0).contains(&v).then_some(v)
    }
    pub fn count(&self) -> Option<u8> {
        let count = self.read(*b"FNum")? as u8;
        (1..=2).contains(&count).then_some(count)
    }
    pub fn value(&self, i: u8, k: &[u8; 2]) -> Option<f32> {
        self.read([b'F', b'0' + i, k[0], k[1]])
    }
    pub fn mode(&self, i: u8) -> Option<f32> {
        self.value(i, b"md").or_else(|| self.value(i, b"Md"))
    }
    pub fn bounds(&self, i: u8) -> Option<(f32, f32)> {
        let (min, max) = (self.value(i, b"Mn")?, self.value(i, b"Mx")?);
        (min >= 500. && min < max && max <= 15000.).then_some((min, max))
    }
    // No generic key/value writes are exported. Only the helper calls these.
    #[cfg(klar_helper)]
    pub fn manual(&self, i: u8, on: bool) -> bool {
        let key = if self.value(i, b"md").is_some() {
            *b"md"
        } else {
            *b"Md"
        };
        let k = [b'F', b'0' + i, key[0], key[1]];
        let Some(info) = self.call(k, 9, 0, &[]) else {
            return false;
        };
        if info.kind != BYTE || info.size != 1 || self.call(k, 6, 1, &[on as u8]).is_none() {
            return false;
        }
        self.confirm(k, on as u8 as f32, 0.)
    }
    #[cfg(klar_helper)]
    fn confirm(&self, key: Key, goal: f32, tolerance: f32) -> bool {
        for delay in [0, 15, 35, 70, 120] {
            std::thread::sleep(std::time::Duration::from_millis(delay));
            if self
                .read(key)
                .is_some_and(|v| (v - goal).abs() <= tolerance)
            {
                return true;
            }
        }
        false
    }
    #[cfg(klar_helper)]
    pub fn target(&self, i: u8, rpm: f32) -> bool {
        let Some((min, max)) = self.bounds(i) else {
            return false;
        };
        if !(min..=max).contains(&rpm) {
            return false;
        }
        let key = [b'F', b'0' + i, b'T', b'g'];
        let Some(info) = self.call(key, 9, 0, &[]) else {
            return false;
        };
        info.kind == FLOAT
            && info.size == 4
            && self.call(key, 6, 4, &rpm.to_le_bytes()).is_some()
            && self.confirm(key, rpm, 2.)
    }
}
#[cfg(not(klar_helper))]
#[no_mangle]
pub unsafe extern "C" fn klar_fan(rpm: &mut i32, max: &mut i32, mode: &mut i32) {
    (*rpm, *max, *mode) = (-1, -1, -1);
    if let Some(s) = Smc::open() {
        if let Some(r) = s.value(0, b"Ac") {
            *rpm = r.round() as i32
        }
        if let Some(r) = s.value(0, b"Mx") {
            *max = r.round() as i32
        }
        if let Some(v) = s.mode(0) {
            *mode = v as i32
        }
        if let Some(n) = s.count() {
            if !(0..n).all(|i| {
                s.bounds(i).is_some()
                    && s.value(i, b"Tg").is_some()
                    && s.mode(i) == Some(*mode as f32)
            }) {
                *mode = -1
            }
        } else {
            *mode = -1
        }
    }
}

#[cfg(not(klar_helper))]
#[no_mangle]
pub extern "C" fn klar_temperatures(cpu: &mut f64, gpu: &mut f64) {
    use std::sync::OnceLock;
    static KEYS: OnceLock<Vec<Key>> = OnceLock::new();
    (*cpu, *gpu) = (-1., -1.);
    let Some(s) = Smc::open() else { return };
    let keys = KEYS.get_or_init(|| {
        let mut found = Vec::new();
        for prefix in [b'p', b'e', b'g'] {
            for &suffix in b"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz" {
                let key = [b'T', prefix, b'0', suffix];
                if s.read(key).is_some_and(|v| (5.0..=125.0).contains(&v)) {
                    found.push(key)
                }
            }
        }
        found
    });
    let mut totals = [0.; 2];
    let mut counts = [0; 2];
    for &key in keys {
        if let Some(v) = s.read(key).filter(|v| (5.0..=125.0).contains(v)) {
            let i = usize::from(key[1] == b'g');
            totals[i] += v as f64;
            counts[i] += 1;
        }
    }
    if counts[0] > 0 {
        *cpu = totals[0] / counts[0] as f64
    }
    if counts[1] > 0 {
        *gpu = totals[1] / counts[1] as f64
    }
}

// No writes or authorization in the probe. Check every fan before asking the
// user to start a privileged session. A high measured RPM alone is not proof
// that the system target is high.
#[cfg(not(klar_helper))]
#[no_mangle]
pub extern "C" fn klar_fan_probe(profile: u32, thermal: u32) -> i32 {
    let Some(s) = Smc::open() else { return -1 };
    let Some(count) = s.count() else { return -1 };
    let mut needed = false;
    for i in 0..count {
        let Some((min, max)) = s.bounds(i) else {
            return -1;
        };
        let (Some(mode), Some(target), Some(_actual)) =
            (s.mode(i), s.value(i, b"Tg"), s.value(i, b"Ac"))
        else {
            return -1;
        };
        if mode != 0. {
            return -2;
        }
        let Some(change) =
            super::fan_policy::needs_change(profile as u8, thermal as u8, min, max, target)
        else {
            return -1;
        };
        needed |= change;
    }
    if needed {
        1
    } else {
        0
    }
}
