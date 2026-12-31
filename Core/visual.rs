#[cfg(windows)]
#[link(name = "msvcrt", kind = "raw-dylib")]
extern "C" {
    fn sin(x: f64) -> f64;
    fn cos(x: f64) -> f64;
    fn sqrt(x: f64) -> f64;
}
#[cfg(windows)]
trait Math {
    fn sin(self) -> f64;
    fn cos(self) -> f64;
    fn sqrt(self) -> f64;
    fn hypot(self, y: f64) -> f64;
}
#[cfg(windows)]
impl Math for f64 {
    fn sin(self) -> f64 {
        unsafe { sin(self) }
    }
    fn cos(self) -> f64 {
        unsafe { cos(self) }
    }
    fn sqrt(self) -> f64 {
        unsafe { sqrt(self) }
    }
    fn hypot(self, y: f64) -> f64 {
        (self * self + y * y).sqrt()
    }
}
#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct Disc {
    x: f64,
    y: f64,
    r: f64,
}

#[no_mangle]
pub unsafe extern "C" fn klar_discs(
    sizes: *const i64,
    count: usize,
    focus: i32,
    out: *mut Disc,
) -> bool {
    if count == 0 || count > 8 || sizes.is_null() || out.is_null() {
        return false;
    }
    let sizes = core::slice::from_raw_parts(sizes, count);
    let discs = core::slice::from_raw_parts_mut(out, count);
    let largest = (*sizes.iter().max().unwrap()).max(1) as f64;
    for (i, d) in discs.iter_mut().enumerate() {
        let angle = i as f64 * 2.399963;
        let orbit = if i == 0 { 0.0 } else { 0.36 };
        let weight = (sizes[i].max(0) as f64 / largest).sqrt();
        let r = (0.097 + 0.138 * weight / ((i + 1) as f64).sqrt())
            * if i as i32 == focus { 1.1 } else { 1.0 };
        *d = Disc {
            x: 0.5 + orbit * angle.cos(),
            y: 0.5 + orbit * angle.sin(),
            r,
        };
    }
    for _ in 0..96 {
        let mut worst = 0.0_f64;
        for i in 0..count {
            for j in i + 1..count {
                let dx = discs[j].x - discs[i].x;
                let dy = discs[j].y - discs[i].y;
                let distance = dx.hypot(dy).max(0.0001);
                let overlap = discs[i].r + discs[j].r + 0.011 - distance;
                if overlap <= 0.0 {
                    continue;
                }
                worst = worst.max(overlap);
                let a = if i as i32 == focus {
                    0.24
                } else if j as i32 == focus {
                    0.76
                } else {
                    0.5
                };
                let push = overlap / distance;
                discs[i].x -= dx * push * a;
                discs[i].y -= dy * push * a;
                discs[j].x += dx * push * (1.0 - a);
                discs[j].y += dy * push * (1.0 - a);
            }
            let d = &mut discs[i];
            d.x = d.x.clamp(d.r, 1.0 - d.r);
            d.y = d.y.clamp(d.r, 1.0 - d.r);
        }
        if worst < 0.0001 {
            break;
        }
    }
    // Keep crowded pages separated even when the solver reaches its iteration cap.
    let mut scale = 1.0_f64;
    for (i, d) in discs.iter().enumerate() {
        for b in &discs[..i] {
            scale = scale.min(((d.x - b.x).hypot(d.y - b.y) - 0.008) / (d.r + b.r));
        }
    }
    for d in discs {
        d.r *= scale;
    }
    true
}
#[no_mangle]
pub unsafe extern "C" fn klar_cpu(before: *const u64, after: *const u64, out: *mut f64) -> bool {
    if before.is_null() || after.is_null() || out.is_null() {
        return false;
    }
    let mut diff = [0.0; 3];
    for i in 0..3 {
        let Some(v) = (*after.add(i)).checked_sub(*before.add(i)) else {
            return false;
        };
        diff[i] = v as f64;
    }
    let total = diff.iter().sum::<f64>();
    if total == 0.0 {
        return false;
    }
    *out = diff[0] * 100.0 / total;
    *out.add(1) = diff[1] * 100.0 / total;
    true
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cpu() {
        let mut out = [0.; 2];
        unsafe {
            assert!(klar_cpu(
                [5, 7, 8].as_ptr(),
                [15, 27, 78].as_ptr(),
                out.as_mut_ptr()
            ));
            assert_eq!(out, [10., 20.]);
            assert!(!klar_cpu(
                [10, 7, 8].as_ptr(),
                [2, 27, 78].as_ptr(),
                out.as_mut_ptr()
            ));
            assert!(!klar_cpu(
                [0; 3].as_ptr(),
                [0; 3].as_ptr(),
                out.as_mut_ptr()
            ));
        }
    }
    #[test]
    fn layout() {
        let mut discs = [Disc::default(); 8];
        for n in 1..=8 {
            for active in -1..n as i32 {
                for sizes in [[1; 8], [0; 8], [i64::MAX, 300, 100, 20, 0, 0, 0, 0]] {
                    assert!(unsafe { klar_discs(sizes.as_ptr(), n, active, discs.as_mut_ptr()) });
                    for (i, d) in discs[..n].iter().enumerate() {
                        assert!(d.x >= d.r && d.x <= 1. - d.r && d.y >= d.r && d.y <= 1. - d.r);
                        for b in &discs[..i] {
                            assert!((d.x - b.x).hypot(d.y - b.y) >= d.r + b.r);
                        }
                    }
                }
            }
        }
    }
}
