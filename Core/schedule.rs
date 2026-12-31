// Order only. Every entry, including a failed metadata lookup, must still
// reach a worker. This score never determines scan options or cache hits.
pub fn cost(name: &[u8], bytes: u64) -> u64 {
    let ext = name.rsplit(|c| *c == b'.').next().unwrap_or_default();
    let factor = if [
        b"zip".as_slice(),
        b"7z",
        b"rar",
        b"3mf",
        b"gz",
        b"tar",
        b"xz",
        b"cab",
        b"jar",
        b"msix",
    ]
    .iter()
    .any(|e| ext.eq_ignore_ascii_case(e))
    {
        12
    } else if [b"dmg".as_slice(), b"pkg", b"msi", b"iso"]
        .iter()
        .any(|e| ext.eq_ignore_ascii_case(e))
    {
        3
    } else {
        1
    };
    bytes.saturating_mul(factor)
}
#[no_mangle]
pub unsafe extern "C" fn klar_scan_cost(name: *const u8, len: usize, bytes: u64) -> u64 {
    if name.is_null() || len > 131072 {
        return bytes;
    }
    cost(core::slice::from_raw_parts(name, len), bytes)
}
#[test]
fn archive_first() {
    assert!(cost(b"archive.ZIP", 87) > cost(b"binary", 182));
    assert!(cost(b"a.3mf", 10) > cost(b"a.mov", 40));
    assert_eq!(cost(b"file.zip.exe", 33), 33);
    assert_eq!(cost(b"data.jar", u64::MAX), u64::MAX);
}

// Return the earliest due indices. Caller owns both disjoint buffers, and
// keeps its snapshot stable until all returned indices have been consumed.
#[no_mangle]
pub unsafe extern "C" fn klar_due_batch(
    deadlines: *const f64,
    n: usize,
    now: f64,
    out: *mut u32,
    capacity: usize,
) -> usize {
    if n > 4096
        || n == 0
        || deadlines.is_null()
        || out.is_null()
        || capacity == 0
        || !now.is_finite()
    {
        return 0;
    }
    let times = core::slice::from_raw_parts(deadlines, n);
    let result = core::slice::from_raw_parts_mut(out, capacity.min(48));
    let mut used = 0;
    for (i, &time) in times.iter().enumerate() {
        if !time.is_finite() || time > now {
            continue;
        }
        if used == result.len() && time >= times[result[used - 1] as usize] {
            continue;
        }
        let mut j = used.min(result.len() - 1);
        while j > 0 && times[result[j - 1] as usize] > time {
            result[j] = result[j - 1];
            j -= 1;
        }
        result[j] = i as u32;
        used = (used + 1).min(result.len());
    }
    used
}
#[test]
fn due_batch_matches_stable_sort() {
    let times: Vec<f64> = (0..4096).map(|i| ((4096 - i) * 37 % 503) as f64).collect();
    let mut expected: Vec<usize> = (0..4096).filter(|&i| times[i] <= 200.).collect();
    expected.sort_by_key(|&i| times[i] as i32);
    for cap in [0, 1, 3, 48, 60] {
        let mut result = [u32::MAX; 60];
        let n =
            unsafe { klar_due_batch(times.as_ptr(), times.len(), 200., result.as_mut_ptr(), cap) };
        assert_eq!(n, cap.min(48));
        for i in 0..n {
            assert_eq!(result[i] as usize, expected[i])
        }
        assert_eq!(result[n], u32::MAX);
    }
}

// Small-file batches spend much of their time opening files. On Windows use
// up to one reader per logical core for these batches, retaining the normal
// CPU reserve as soon as a heavier item is queued.
#[no_mangle]
pub extern "C" fn klar_batch_workers(cores: u32, files: u32, largest_cost: u64) -> u32 {
    if largest_cost > 0 && largest_cost < 65536 && files >= 128 {
        return cores.clamp(1, 8).min(files);
    }
    super::guard::klar_av_parallelism(cores, files)
}
#[test]
fn small_batches_keep_the_cpu_reserve() {
    assert_eq!(klar_batch_workers(4, 2048, 128), 4);
    assert_eq!(klar_batch_workers(4, 2048, 65536), 2);
    assert_eq!(klar_batch_workers(4, 48, 128), 2);
    assert_eq!(klar_batch_workers(32, 2048, 128), 8);
    assert_eq!(klar_batch_workers(4, 0, 0), 0);
}
