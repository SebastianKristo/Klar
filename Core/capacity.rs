// Value type passed by reference from Swift and C#. No wall clock or retained state.
#[repr(C)]
#[derive(Default)]
pub struct Capacity {
    total: i64,
    free: i64,
    used: i64,
    first: i64,
    minimum: i64,
    maximum: i64,
    change: i64,
    deficit: i64,
    fraction: f64,
}

pub fn deficit(free: i64, total: i64) -> i64 {
    if total <= 0 || free < 0 || free > total {
        return 0;
    }
    // Ceiling, without multiplying byte counts or overflowing on large volumes.
    (total / 10 + i64::from(total % 10 != 0) - free).max(0)
}

#[no_mangle]
pub extern "C" fn klar_capacity(c: &mut Capacity, free: i64, total: i64) {
    if total <= 0 || free < 0 || free > total {
        *c = Capacity::default();
        return;
    }
    if c.total != total {
        c.first = free;
        c.minimum = free;
        c.maximum = free;
    }
    c.total = total;
    c.free = free;
    c.used = total - free;
    c.minimum = c.minimum.min(free);
    c.maximum = c.maximum.max(free);
    c.change = free - c.first;
    c.deficit = deficit(free, total);
    c.fraction = c.used as f64 / total as f64;
}

#[test]
fn storage_changes() {
    let mut c = Capacity::default();
    klar_capacity(&mut c, 8, 101);
    assert_eq!((c.used, c.deficit, c.change), (93, 3, 0));
    klar_capacity(&mut c, 19, 101);
    klar_capacity(&mut c, 11, 101);
    assert_eq!((c.minimum, c.maximum, c.change, c.deficit), (8, 19, 3, 0));
    klar_capacity(&mut c, 0, 100);
    assert_eq!((c.change, c.deficit, c.fraction), (0, 10, 1.0));
}
#[test]
fn storage_limits() {
    let mut c = Capacity::default();
    klar_capacity(&mut c, i64::MAX, i64::MAX);
    assert_eq!(c.used, 0);
    klar_capacity(&mut c, 0, i64::MAX);
    assert_eq!(c.deficit, 922337203685477581);
    for (free, total) in [(-1, 10), (0, 0), (101, 100)] {
        klar_capacity(&mut c, free, total);
        assert_eq!((c.total, c.change, c.maximum), (0, 0, 0));
    }
}
