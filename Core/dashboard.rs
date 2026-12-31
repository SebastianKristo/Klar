// Shared by the macOS static library and the freestanding Windows DLL.
fn version(bytes: &[u8]) -> Option<u64> {
    let mut fields = bytes.split(|&b| b == b'.');
    let mut result = 0u64;
    for _ in 0..3 {
        let value = fields.next()?;
        if value.is_empty() || value.len() > 6 || (value.len() > 1 && value[0] == b'0') {
            return None;
        }
        let mut n = 0u64;
        for &b in value {
            if !b.is_ascii_digit() {
                return None;
            }
            n = n * 10 + (b - b'0') as u64;
        }
        result = result * 1_000_000 + n;
    }
    if fields.next().is_none() {
        Some(result)
    } else {
        None
    }
}
/// Negative means invalid. Accept exactly three decimal components.
#[no_mangle]
pub unsafe extern "C" fn klar_version_key(bytes: *const u8, len: usize) -> i64 {
    if bytes.is_null() || len > 20 {
        return -1;
    }
    version(core::slice::from_raw_parts(bytes, len)).map_or(-1, |v| v as i64)
}
/// Emit normalized samples with monotone cubic interpolation. Never overshoot
/// measured extrema or invent a history before the first sample.
#[no_mangle]
pub unsafe extern "C" fn klar_plot(
    input: *const f64,
    n: usize,
    ceiling: f64,
    output: *mut f64,
    capacity: usize,
) -> usize {
    if n == 0
        || n > 256
        || input.is_null()
        || output.is_null()
        || !ceiling.is_finite()
        || ceiling <= 0.
        || capacity < 1 + (n - 1) * 4
    {
        return 0;
    }
    let samples = core::slice::from_raw_parts(input, n);
    if samples.iter().any(|x| !x.is_finite() || *x < 0.) {
        return 0;
    }
    let value = |i: usize| (samples[i.min(n - 1)] / ceiling).min(1.);
    let slope = |i: usize| {
        let a = value(i) - value(i.saturating_sub(1));
        let b = value(i + 1) - value(i);
        if a * b <= 0. {
            0.
        } else {
            2. * a * b / (a + b)
        }
    };
    *output = value(0);
    for i in 1..n {
        let a = value(i - 1);
        let b = value(i);
        for j in 1..=4 {
            let t = j as f64 / 4.;
            let s = 1. - t;
            let v = a + (b - a) * t * t * (3. - 2. * t) + t * s * (s * slope(i - 1) - t * slope(i));
            *output.add(4 * (i - 1) + j) = v.max(a.min(b)).min(a.max(b));
        }
    }
    1 + 4 * (n - 1)
}
#[test]
fn release_order() {
    assert!(version(b"4.10.0") > version(b"4.9.999"));
    for s in [
        "1",
        "1.2.",
        "-1.1.0",
        "1.02.3",
        "4.0.0-beta",
        "1.2.3.4",
        "9999999.1.1",
    ] {
        assert_eq!(version(s.as_bytes()), None);
    }
}
#[test]
fn monotone() {
    let samples = [0., 25., 100., 80., 80.];
    let mut out = [0.; 17];
    unsafe {
        assert_eq!(
            klar_plot(samples.as_ptr(), 5, 100., out.as_mut_ptr(), 16),
            0
        );
        assert_eq!(
            klar_plot(samples.as_ptr(), 5, 100., out.as_mut_ptr(), 17),
            17
        );
        assert_eq!(
            klar_plot([f64::NAN].as_ptr(), 1, 1., out.as_mut_ptr(), 17),
            0
        );
    }
    for i in 0..4 {
        let (a, b) = (samples[i] / 100., samples[i + 1] / 100.);
        assert_eq!(out[i * 4], a);
        assert!(out[i * 4..=i * 4 + 4]
            .iter()
            .all(|v| *v >= a.min(b) && *v <= a.max(b)));
    }
}

/// CPU percent for counters expressed in ticks. Negative means no comparable sample.
#[no_mangle]
pub extern "C" fn klar_process_cpu(old: u64, new: u64, dt: f64, hz: f64, cores: u32) -> f64 {
    if new < old || !dt.is_finite() || dt <= 0. || !hz.is_finite() || hz <= 0. || cores == 0 {
        return -1.;
    }
    let value = (new - old) as f64 * 100. / hz / dt / cores as f64;
    if value.is_finite() {
        value
    } else {
        -1.
    }
}
/// Return the indices of up to five highest valid readings without sorting the full list.
#[no_mangle]
pub unsafe extern "C" fn klar_leaders(
    input: *const f64,
    n: usize,
    output: *mut u32,
    capacity: usize,
) -> usize {
    if input.is_null() || output.is_null() || n > 1_000_000 || capacity == 0 {
        return 0;
    }
    let values = core::slice::from_raw_parts(input, n);
    let best = core::slice::from_raw_parts_mut(output, capacity.min(5));
    let mut count = 0;
    for (i, &v) in values.iter().enumerate() {
        if !v.is_finite() || v < 0. {
            continue;
        }
        let mut slot = count;
        while slot > 0 && values[best[slot - 1] as usize] < v {
            if slot < best.len() {
                best[slot] = best[slot - 1];
            }
            slot -= 1;
        }
        if slot < best.len() {
            best[slot] = i as u32;
            count = (count + 1).min(best.len());
        }
    }
    count
}
#[test]
fn leaders() {
    let mut result = [0; 5];
    let values = [1., 100., -1., f64::NAN, 3., 3., 4., 10.];
    assert_eq!(
        unsafe { klar_leaders(values.as_ptr(), values.len(), result.as_mut_ptr(), 5) },
        5
    );
    assert_eq!(result, [1, 7, 6, 4, 5]);
    assert_eq!(klar_process_cpu(1, 201, 1., 100., 4), 50.);
    assert_eq!(klar_process_cpu(2, 1, 1., 100., 4), -1.);
}
