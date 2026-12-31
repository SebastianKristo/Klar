// Exercise the helper's actual wire protocol without linking any hardware methods.
use super::*;
use std::cell::Cell;
pub struct Smc {
    pub mode: Cell<f32>,
    pub target: Cell<f32>,
}
impl Smc {
    pub fn open() -> Option<Self> {
        Some(Self {
            mode: Cell::new(0.),
            target: Cell::new(2500.),
        })
    }
    pub fn count(&self) -> Option<u8> {
        Some(1)
    }
    pub fn mode(&self, _: u8) -> Option<f32> {
        Some(self.mode.get())
    }
    pub fn bounds(&self, _: u8) -> Option<(f32, f32)> {
        Some((2317., 6550.))
    }
    pub fn value(&self, _: u8, _: &[u8; 2]) -> Option<f32> {
        Some(self.target.get())
    }
    pub fn manual(&self, _: u8, on: bool) -> bool {
        self.mode.set(if on { 1. } else { 0. });
        true
    }
    pub fn target(&self, _: u8, v: f32) -> bool {
        self.target.set(v);
        true
    }
}
#[test]
fn protocol() {
    for end in [Some(0), Some(99), None] {
        let (mut client, mut worker) = UnixStream::pair().unwrap();
        let thread = std::thread::spawn(move || {
            let device = Smc::open().unwrap();
            let result = serve(&device, &mut worker, 1);
            assert_eq!(result.is_ok(), end == Some(0));
            assert_eq!(device.mode.get(), 0.);
        });
        for command in [1u8, 17, 33, 2, 3, 3, 1] {
            client.write_all(&[command]).unwrap();
            let mut reply = [0];
            client.read_exact(&mut reply).unwrap();
            assert_eq!(reply[0], command & 15);
        }
        if let Some(command) = end {
            client.write_all(&[command]).unwrap();
        }
        drop(client);
        thread.join().unwrap();
    }
}
