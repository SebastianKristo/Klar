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
    let mut varying = 0i64;
    let mut first = 0;
    for (i, &size) in sizes.iter().enumerate() {
        if size > 0 {
            if n == 0 {
                first = size;
            }
            varying |= first ^ size;
            order[n] = i as u32;
            n += 1
        }
    }
    if n < 2 {
        return 0;
    }
    if varying == 0 {
        return n;
    }
    let mut in_order = true;
    let mut buckets = [0u32; 256];
    for shift in (0..64).step_by(8) {
        // A constant byte is an identity permutation in a stable radix sort.
        if (varying >> shift) & 255 == 0 {
            continue;
        }
        let (src, dst) = if in_order {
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
        in_order = !in_order;
        for b in &mut buckets {
            *b = 0;
        }
    }
    let id = |i: usize, sorted: &[u32]| if in_order { sorted[i] } else { temp[i] };
    let mut written = 0;
    let mut start = 0;
    while start < n {
        let mut end = start + 1;
        while end < n && sizes[id(start, order) as usize] == sizes[id(end, order) as usize] {
            end += 1;
        }
        if end - start > 1 {
            for j in start..end {
                order[written] = id(j, order);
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

#[test]
fn sparse_radix_passes() {
    for mask in 0u64..256 {
        let mut v = 1i64;
        for byte in 0..8 {
            if mask & (1 << byte) != 0 {
                v |= 2 << (byte * 8);
            }
        }
        let sizes = [v, 1, 0, v, -1, 1, 99];
        let mut ids = [0; 7];
        let mut tmp = [0; 7];
        let n = unsafe {
            klar_groups(
                sizes.as_ptr(),
                sizes.len(),
                ids.as_mut_ptr(),
                tmp.as_mut_ptr(),
            )
        };
        let expected = if v == 1 { [0, 1, 3, 5] } else { [1, 5, 0, 3] };
        assert_eq!(ids[..n], expected);
    }
}

// Bit 3 marks a supported photo. Accept ASCII extensions without allocating
// lowercase strings in either front end. Low bits retain the category ABI.
fn classify(ext: &[u8], size: i64, limit: i64, age: f64, days: i32, mac: bool) -> i32 {
    let mut folded = [0u8; 16];
    let n = if ext.len() <= folded.len() {
        ext.len()
    } else {
        0
    };
    for i in 0..n {
        folded[i] = ext[i].to_ascii_lowercase();
    }
    let s = &folded[..n];
    let image = matches!(s, b"jpg" | b"jpeg" | b"png" | b"tif" | b"tiff" | b"bmp")
        || (mac && matches!(s, b"heic" | b"heif" | b"webp" | b"avif"));
    let group = unsafe { klar_category(s.as_ptr(), n, size, limit, age, days) };
    group | if image { 8 } else { 0 }
}

#[no_mangle]
pub unsafe extern "C" fn klar_file_flags(
    p: *const u8,
    n: usize,
    size: i64,
    limit: i64,
    age: f64,
    days: i32,
) -> i32 {
    let ext = if !p.is_null() && n <= 16 {
        core::slice::from_raw_parts(p, n)
    } else {
        &[]
    };
    classify(ext, size, limit, age, days, true)
}

#[no_mangle]
pub unsafe extern "C" fn klar_win_flags(p: *const u16, n: usize, size: i64, age: f64) -> i32 {
    let mut ext = [0u8; 16];
    let n = if !p.is_null() && n <= 16 { n } else { 0 };
    for i in 0..n {
        ext[i] = u8::try_from(*p.add(i)).unwrap_or(0);
    }
    classify(&ext[..n], size, 100_000_000, age, 180, false)
}
#[test]
fn flags() {
    assert_eq!(classify(b"HeIF", 1, 2, 0., 1, true), 8);
    assert_eq!(classify(b"TIF", 2, 2, 0., 1, true), 9);
    assert_eq!(classify(b"MSIXBUNDLE", 1, 2, 0., 1, false), 4);
    for (s, want) in [
        ("JpG", 8),
        ("BMP", 8),
        ("HeIC", 0),
        ("ONNX", 3),
        ("å", 0),
        ("longextensionlong", 0),
    ] {
        let v: Vec<_> = s.encode_utf16().collect();
        assert_eq!(unsafe { klar_win_flags(v.as_ptr(), v.len(), 1, 0.) }, want);
    }
}

// Applies only to bulk cleanup. A person may still inspect individual items.
#[no_mangle]
pub unsafe extern "C" fn klar_review_only(path: *const u8, n: usize) -> bool {
    if path.is_null() || n == 0 {
        return true;
    }
    let path = core::slice::from_raw_parts(path, n);
    path.split(|c| *c == b'/' || *c == b'\\').any(|component| {
        [
            b"spotify".as_slice(),
            b"gradle",
            b"mobilesync",
            b".xcarchive",
        ]
        .iter()
        .any(|key| {
            component
                .windows(key.len())
                .any(|w| w.eq_ignore_ascii_case(key))
        }) || component.eq_ignore_ascii_case(b"Archives")
            || component.eq_ignore_ascii_case(b"iOS DeviceSupport")
    })
}
#[test]
fn bulk_exclusions() {
    for path in [
        "com.spotify.client",
        "/Developer/Xcode/Archives/2026",
        "/cache/.gradle",
        "MobileSync/Backup",
        "test.xcarchive",
    ] {
        assert!(unsafe { klar_review_only(path.as_ptr(), path.len()) });
    }
    assert!(!unsafe { klar_review_only(b"logs".as_ptr(), 4) });
}
