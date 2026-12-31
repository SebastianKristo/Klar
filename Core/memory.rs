// Three snapshots on each side. Reject missing or impossible samples instead of
// reporting a failed read as a successful reduction to zero.
#[repr(C)]
#[derive(Default)]
pub struct MemoryChange {
    before: i64,
    after: i64,
    delta: i64,
}
#[no_mangle]
pub extern "C" fn klar_memory_change(
    samples: &[i64; 6],
    total: i64,
    out: &mut MemoryChange,
) -> i32 {
    *out = MemoryChange::default();
    if total <= 0 || samples.iter().any(|&v| v < 0 || v > total) {
        return 0;
    }
    fn median(a: i64, b: i64, c: i64) -> i64 {
        a.min(b).max(a.max(b).min(c))
    }
    let [a, b, c, d, e, f] = *samples;
    out.before = median(a, b, c);
    out.after = median(d, e, f);
    out.delta = out.after - out.before;
    1
}
#[no_mangle]
pub extern "C" fn klar_ram_parts(
    total: i64,
    active: i64,
    wired: i64,
    compressed: i64,
    out: &mut [i64; 4],
) -> i32 {
    *out = [0; 4];
    if total <= 0
        || active < 0
        || wired < 0
        || compressed < 0
        || wired > total
        || compressed > total - wired
        || active > total - wired - compressed
    {
        return 0;
    }
    *out = [
        active,
        wired,
        compressed,
        total - active - wired - compressed,
    ];
    1
}
#[test]
fn median_preserves_losses() {
    let mut out = MemoryChange::default();
    assert_eq!(klar_memory_change(&[5, 6, 98, 7, 1, 8], 100, &mut out), 1);
    assert_eq!((out.before, out.after, out.delta), (6, 7, 1));
    klar_memory_change(&[4, 5, 3, 1, 1, 0], 100, &mut out);
    assert_eq!(out.delta, -3);
    assert_eq!(klar_memory_change(&[-1, 1, 1, 1, 1, 1], 100, &mut out), 0);
    assert_eq!(out.delta, 0);
}
#[test]
fn valid_parts_only() {
    let mut out = [0; 4];
    assert_eq!(klar_ram_parts(16, 3, 4, 5, &mut out), 1);
    assert_eq!(out, [3, 4, 5, 4]);
    assert_eq!(klar_ram_parts(16, i64::MAX, 3, 7, &mut out), 0);
    assert_eq!(out, [0; 4]);
}
