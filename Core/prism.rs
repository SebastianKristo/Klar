// Shared raster for small illuminated badges. Output is premultiplied BGRA.
#[no_mangle]
pub unsafe extern "C" fn klar_badge(
    out: *mut u8,
    len: usize,
    edge: usize,
    rgb: u32,
    shape: u32,
) -> i32 {
    if out.is_null() || !(8..=512).contains(&edge) || len < edge * edge * 4 {
        return 0;
    }
    let pixels = core::slice::from_raw_parts_mut(out, edge * edge * 4);
    let unit = 2.0 / edge as f32;
    for (i, pixel) in pixels.chunks_exact_mut(4).enumerate() {
        let x = (i % edge) as f32 * unit + unit * 0.5 - 1.;
        let y = (i / edge) as f32 * unit + unit * 0.5 - 0.96;
        let distance = |y: f32| {
            let (u, v) = (x.abs(), y.abs());
            let r = u * u + v * v;
            match shape % 4 {
                0 => r,
                1 => u * u * u * u + v * v * v * v + 0.63 * u * u * v * v,
                2 => 0.82 * (u.max(0.5 * u + 0.866 * v)) + 0.32 * r,
                _ => r + 1.55 * u * u * v * v,
            }
        };
        let d = distance(y);
        let alpha = ((0.89 - d.min(distance(y - 0.075))) / (2. * unit) + 0.5).clamp(0., 1.);
        let rim = (1. - (d - 0.805).abs() * 16.).max(0.);
        let spot = (1. - (x + 0.31) * (x + 0.31) * 1.6 - (y + 0.59) * (y + 0.59) * 5.).max(0.);
        // Bevel highlight, recessed face, soft reflected light along the lower lip.
        let bevel = (1. - (d - 0.73).abs() * 9.).max(0.);
        let lip = (1. - (y - 0.70 + x * x * 0.45).abs() * 7.).max(0.) * (1. - x * x);
        let reflection =
            (1. - (y + 0.54 - x * 0.18 + x * x * 0.29).abs() * 18.).max(0.) * (1. - x.abs());
        let light =
            (0.82 - 0.5 * y + 0.16 * x - 0.23 * d + 0.24 * bevel + 0.44 * lip).clamp(0.24, 1.25);
        let gloss = (0.47 * spot * spot + rim * (0.42 - 0.22 * y) + 0.30 * reflection + 0.10 * lip)
            .clamp(0., 1.);
        for c in 0..3 {
            let color = ((rgb >> (c * 8)) & 255) as f32;
            let value = if d > 0.89 {
                color * 0.27
            } else {
                color * light + (255. - color * light) * gloss
            };
            pixel[c] = (alpha * value.clamp(0., 255.)) as u8;
        }
        pixel[3] = (alpha * 255.) as u8;
    }
    1
}

// A single disk and memory pressure scale for the two native menus.
#[no_mangle]
pub extern "C" fn klar_gauge(value: f64, kind: u32) -> u32 {
    if !value.is_finite() || value < 0. {
        return 0;
    }
    let level = if kind == 2 { 100. - value } else { value };
    let (warn, critical) = match kind {
        0 => (80., 90.),
        1 => (75., 90.),
        2 => (70., 85.),
        _ => (65., 90.),
    };
    if level >= critical {
        2
    } else if level >= warn {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn masks() {
        let mut data = [0u8; 64 * 64 * 4];
        for k in 0..4 {
            unsafe {
                assert_eq!(klar_badge(data.as_mut_ptr(), 1, 64, 0, k), 0);
                assert_eq!(
                    klar_badge(data.as_mut_ptr(), data.len(), 64, 0x8429fa, k),
                    1
                );
            }
            assert_eq!(data[3], 0);
            assert_eq!(data[(32 * 64 + 32) * 4 + 3], 255);
            assert!(data
                .chunks_exact(4)
                .all(|p| p[..3].iter().all(|v| *v <= p[3])));
        }
    }
    #[test]
    fn warnings() {
        assert_eq!(klar_gauge(15., 2), 2);
        assert_eq!(klar_gauge(85., 0), 1);
        assert_eq!(klar_gauge(95., 3), 2);
        assert_eq!(klar_gauge(f64::NAN, 2), 0);
    }
}
