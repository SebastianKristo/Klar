// Caller supplies two non-overlapping arrays of count u32s. Stable radix sorting
// keeps the original order within a size group. Only return nonempty groups of 2+.
#[no_mangle]
pub unsafe extern "C" fn klar_groups(
    sizes: *const i64,
    count: usize,
    order: *mut u32,
    temp: *mut u32,
) -> usize {
    if count < 2
        || count > i32::MAX as usize
        || sizes.is_null()
        || order.is_null()
        || temp.is_null()
    {
        return 0;
    }
    let sizes = core::slice::from_raw_parts(sizes, count);
    let order = core::slice::from_raw_parts_mut(order, count);
    let temp = core::slice::from_raw_parts_mut(temp, count);
    let mut n = 0;
    for (i, &size) in sizes.iter().enumerate() {
        if size > 0 {
            order[n] = i as u32;
            n += 1
        }
    }
    let mut buckets = [0u32; 256];
    for shift in (0..64).step_by(8) {
        let (src, dst) = if shift % 16 == 0 {
            (&order[..n], &mut temp[..n])
        } else {
            (&temp[..n], &mut order[..n])
        };
        let bucket = |i: u32| ((sizes[i as usize] >> shift) & 255) as usize;
        for &i in src {
            buckets[bucket(i)] += 1;
        }
        let mut base = 0;
        for b in &mut buckets {
            let old = *b;
            *b = base;
            base += old;
        }
        for &i in src {
            let pos = &mut buckets[bucket(i)];
            dst[*pos as usize] = i;
            *pos += 1;
        }
        for b in &mut buckets {
            *b = 0;
        }
    }
    let mut written = 0;
    let mut start = 0;
    while start < n {
        let mut end = start + 1;
        while end < n && sizes[order[start] as usize] == sizes[order[end] as usize] {
            end += 1;
        }
        if end - start > 1 {
            for j in start..end {
                order[written] = order[j];
                written += 1;
            }
        }
        start = end;
    }
    written
}

#[no_mangle]
pub unsafe extern "C" fn klar_category(
    ext: *const u8,
    len: usize,
    size: i64,
    limit: i64,
    age: f64,
    days: i32,
) -> i32 {
    let ext = if len > 0 && len <= 16 && !ext.is_null() {
        core::slice::from_raw_parts(ext, len)
    } else {
        &[]
    };
    if matches!(
        ext,
        b"gguf" | b"safetensors" | b"ckpt" | b"mlmodel" | b"onnx"
    ) {
        return 3;
    }
    if matches!(
        ext,
        b"pkg" | b"dmg" | b"mpkg" | b"msi" | b"msix" | b"iso" | b"msixbundle"
    ) {
        return 4;
    }
    if size >= limit {
        return 1;
    }
    if age > days as f64 * 86400. {
        return 2;
    }
    0
}
#[test]
fn category() {
    let check =
        |s: &str, size, age| unsafe { klar_category(s.as_ptr(), s.len(), size, 100, age, 1) };
    assert_eq!(check("txt", 99, 86400.), 0);
    assert_eq!(check("txt", 100, 86401.), 1);
    assert_eq!(check("txt", 99, 86401.), 2);
    assert_eq!(check("onnx", 101, 0.), 3);
    assert_eq!(check("msix", 111, 0.), 4);
}
#[test]
fn groups() {
    for n in [0, 1, 2, 31, 1024, 10001] {
        let mut ids = vec![0; n];
        let mut scratch = vec![0; n];
        let sizes: Vec<i64> = (0..n)
            .map(|i| match i % 7 {
                0 => 0,
                1 => -1,
                2 => i64::MAX,
                3 => i as i64 + 10000,
                _ => ((i * 73) % 213) as i64,
            })
            .collect();
        let mut reference = std::collections::BTreeMap::new();
        for (i, &v) in sizes.iter().enumerate() {
            if v > 0 {
                reference.entry(v).or_insert_with(Vec::new).push(i as u32)
            }
        }
        let expected: Vec<_> = reference
            .into_values()
            .filter(|v| v.len() > 1)
            .flatten()
            .collect();
        let len = unsafe { klar_groups(sizes.as_ptr(), n, ids.as_mut_ptr(), scratch.as_mut_ptr()) };
        assert_eq!(ids[..len], expected);
    }
}
