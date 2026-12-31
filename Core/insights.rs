/// 0 normal, 1 disk, 2 RAM, 3 sustained CPU, 4 low battery, 5 high thermal state.
#[no_mangle]
pub extern "C" fn klar_advice(
    free: i64,
    total: i64,
    memory: f64,
    busy_mean: f64,
    samples: u32,
    battery: i32,
    thermal: i32,
) -> i32 {
    if thermal >= 2 {
        return 5;
    }
    if (0..=15).contains(&battery) {
        return 4;
    }
    if super::capacity::deficit(free, total) > 0 {
        return 1;
    }
    if memory >= 0.9 {
        return 2;
    }
    if samples >= 5 && busy_mean >= 85.0 {
        return 3;
    }
    0
}
/// Rate in bytes per second. Discard counter resets.
#[no_mangle]
pub extern "C" fn klar_rate(previous: u64, current: u64, seconds: f64) -> i64 {
    if !seconds.is_finite() || seconds <= 0.0 || current < previous {
        return 0;
    }
    ((current - previous) as f64 / seconds + 0.5) as i64
}
/// Calculates offsets of 8 KiB samples. Sample matches still require a full digest.
#[no_mangle]
pub extern "C" fn klar_offset(bytes: i64, slot: i32) -> i64 {
    if bytes <= 131072 {
        return -1;
    }
    match slot {
        0 => 0,
        1 => (bytes - 8192) / 2,
        2 => bytes - 8192,
        _ => -1,
    }
}
#[test]
fn advice() {
    assert_eq!(klar_advice(10, 100, 0.89, 85., 4, -1, 0), 0);
    assert_eq!(klar_advice(10, 100, 0.89, 85., 5, -1, 0), 3);
    assert_eq!(klar_advice(10, 100, 0.90, 85., 5, -1, 0), 2);
    assert_eq!(klar_advice(9, 100, 0.90, 85., 5, -1, 0), 1);
    assert_eq!(klar_advice(9, 100, 0.90, 85., 5, 15, 0), 4);
    assert_eq!(klar_advice(9, 100, 0.90, 85., 5, 15, 2), 5);
    assert_eq!(klar_offset(131072, 0), -1);
    assert_eq!(klar_offset(200000, 1), 95904);
}

// Accumulate counter deltas before rounding the combined rate. Each direction
// is independent. A device reset contributes nothing to the affected interval.
#[repr(C)]
#[derive(Default)]
pub struct Meter {
    total: i64,
    peak: i64,
    pending: i64,
    rate: i64,
}
#[no_mangle]
pub extern "C" fn klar_delta(m: &mut Meter, previous: u64, current: u64) {
    m.pending = m
        .pending
        .saturating_add(current.saturating_sub(previous).min(i64::MAX as u64) as i64);
}
#[no_mangle]
pub extern "C" fn klar_tick(m: &mut Meter, seconds: f64) {
    let amount = core::mem::take(&mut m.pending);
    m.rate = klar_rate(0, amount as u64, seconds);
    if seconds.is_finite() && seconds > 0.0 {
        m.total = m.total.saturating_add(amount);
        m.peak = m.peak.max(m.rate);
    }
}
#[test]
fn network_session() {
    let mut m = Meter::default();
    klar_delta(&mut m, 1, 2);
    klar_delta(&mut m, 50, 51);
    klar_delta(&mut m, 99, 3);
    klar_tick(&mut m, 2.);
    assert_eq!((m.rate, m.total, m.peak), (1, 2, 1));
    klar_delta(&mut m, 1, 100);
    klar_tick(&mut m, 0.);
    klar_tick(&mut m, 2.);
    assert_eq!((m.rate, m.total, m.peak), (0, 2, 1));
}

/// Shared CPU and RAM summary. Invalid observations break a sustained run.
/// The most recent five observations determine alerts independently of the plot.
#[repr(C)]
#[derive(Default)]
pub struct Series {
    mean: f64,
    peak: f64,
    recent: f64,
    valid: u32,
    consecutive: u32,
}
#[no_mangle]
pub unsafe extern "C" fn klar_series(
    values: *const f64,
    count: usize,
    range: usize,
    out: &mut Series,
) {
    *out = Series::default();
    if values.is_null() || count == 0 || count > 40 {
        return;
    }
    let samples = core::slice::from_raw_parts(values, count);
    for (i, &v) in samples.iter().rev().enumerate() {
        if !v.is_finite() || !(0.0..=100.0001).contains(&v) {
            continue;
        }
        let v = v.min(100.0);
        if i < range {
            out.peak = out.peak.max(v);
            out.mean += v;
            out.valid += 1;
        }
        if i < 5 && i == out.consecutive as usize {
            out.recent += v;
            out.consecutive += 1;
        }
    }
    out.mean /= out.valid.max(1) as f64;
    out.recent /= out.consecutive.max(1) as f64;
}
#[test]
fn plot_and_alert_windows() {
    let mut s = Series::default();
    let data = [10., 90., 80., 90., 90., 85.];
    unsafe { klar_series(data.as_ptr(), 6, 2, &mut s) }
    assert_eq!((s.mean, s.peak, s.valid), (87.5, 90., 2));
    assert_eq!((s.recent, s.consecutive), (87., 5));
    let broken = [100., 95., f64::NAN, 90., 80.];
    unsafe { klar_series(broken.as_ptr(), 5, 40, &mut s) }
    assert_eq!((s.valid, s.recent, s.consecutive), (4, 85., 2));
    unsafe { klar_series(core::ptr::null(), 0, 40, &mut s) }
    assert_eq!((s.valid, s.peak), (0, 0.));
}
