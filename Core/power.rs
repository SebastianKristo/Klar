// Battery current is signed, even when IOKit supplies an unsigned 32-bit value.
#[no_mangle]
pub extern "C" fn klar_battery_watts(mv: i32, ma: i32) -> f64 {
    let w = mv as f64 * ma as f64 / 1_000_000.;
    if !(1000..=30000).contains(&mv) || w.abs() >= 500. {
        f64::NAN
    } else {
        w
    }
}
#[no_mangle]
pub extern "C" fn klar_health(cpu: f64, memory: f64, disk: f64, thermal: u32) -> i32 {
    if ![cpu, memory, disk]
        .iter()
        .all(|n| (0.0..=100.0).contains(n))
    {
        return -1;
    }
    let load =
        (cpu - 45.).max(0.) * 0.35 + (memory - 65.).max(0.) * 0.7 + (disk - 80.).max(0.) * 1.35;
    (100. - load - [0., 5., 20., 35.][thermal.min(3) as usize])
        .round()
        .max(0.) as i32
}
#[test]
fn current() {
    assert!((klar_battery_watts(11062, -1187) + 13.130594).abs() < 0.0001);
    assert_eq!(klar_battery_watts(12000, 500), 6.);
    assert_eq!(klar_battery_watts(12000, 0), 0.);
    assert!(klar_battery_watts(0, 1).is_nan());
    assert_eq!(klar_health(0., 10., 20., 0), 100);
    assert!(klar_health(90., 95., 95., 2) < 50);
}
