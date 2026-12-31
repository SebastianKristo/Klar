// 9x8 grayscale, row major. Compare edges and coarse regional brightness.
// Exclude flat images where a difference hash conveys little information.
#[no_mangle]
pub unsafe extern "C" fn klar_photo(pixels: *const u8, hash: &mut u64, tone: &mut u32) -> bool {
    if pixels.is_null() {
        return false;
    }
    let p = core::slice::from_raw_parts(pixels, 72);
    let (mut lo, mut hi) = (255u8, 0u8);
    let mut sums = [0u32; 4];
    let mut h = 0u64;
    for (y, row) in p.chunks_exact(9).enumerate() {
        for (x, pair) in row.windows(2).enumerate() {
            let v = pair[0];
            h = (h << 1) | u64::from(v > pair[1]);
            lo = lo.min(v);
            hi = hi.max(v);
            sums[(y / 4) * 2 + x / 4] += v as u32;
        }
    }
    *hash = h;
    *tone = u32::from_le_bytes(sums.map(|s| (s / 16) as u8));
    hi - lo >= 12
}
#[no_mangle]
pub extern "C" fn klar_distance(h: u64, a: u32, other: u64, b: u32) -> u32 {
    let d = (h ^ other).count_ones();
    if d > 4 {
        return d;
    }
    let diff: u32 = a
        .to_le_bytes()
        .iter()
        .zip(b.to_le_bytes())
        .map(|(x, y)| x.abs_diff(y) as u32)
        .sum();
    if diff > 4 * 36 {
        65
    } else {
        d
    }
}
#[test]
fn image_edges() {
    let (mut h, mut t) = (0, 0);
    unsafe {
        assert!(!klar_photo([127; 72].as_ptr(), &mut h, &mut t));
        let ramp: [u8; 72] = core::array::from_fn(|n| (n % 9 * 20) as u8);
        assert!(klar_photo(ramp.as_ptr(), &mut h, &mut t));
    }
    assert_eq!(klar_distance(h, t, h ^ 15, t), 4);
    assert!(klar_distance(h, t, h, u32::MAX) > 4);
}

// Five disjoint bands guarantee a shared key for any pair within four bits.
// One-based links let a zero-initialized table represent an empty index.
pub const BUCKETS: usize = 5 * 8192;
#[derive(Default)]
#[repr(C)]
pub struct PhotoNode {
    hash: u64,
    tone: u32,
    next: [u32; 5],
}
pub fn lookup(
    heads: &mut [u32],
    nodes: &[PhotoNode],
    hash: u64,
    tone: u32,
) -> Result<usize, PhotoNode> {
    let keys = [0usize, 1, 2, 3, 4].map(|i| i * 8192 + ((hash >> (13 * i)) & 8191) as usize);
    let mut best = (5u32, usize::MAX);
    let mut node = PhotoNode {
        hash,
        tone,
        ..Default::default()
    };
    for (i, &key) in keys.iter().enumerate() {
        let mut link = heads[key] as usize;
        node.next[i] = heads[key];
        while link > 0 && link <= nodes.len() {
            let old = &nodes[link - 1];
            let distance = klar_distance(hash, tone, old.hash, old.tone);
            best = best.min((distance, link - 1));
            let next = old.next[i] as usize;
            if next >= link {
                break;
            }
            link = next;
        }
        // Exact edge matches must also be in the first bucket.
        if best.0 == 0 {
            break;
        }
    }
    if best.0 <= 4 {
        return Ok(best.1);
    }
    for key in keys {
        heads[key] = nodes.len() as u32 + 1
    }
    Err(node)
}

// Caller provides BUCKETS zeroed heads and room for count nodes. Calls must
// use increasing indices. Skipped and matching photos never become heads.
#[no_mangle]
pub unsafe extern "C" fn klar_match_photo(
    pixels: *const u8,
    heads: *mut u32,
    buckets: usize,
    nodes: *mut PhotoNode,
    count: usize,
    index: usize,
) -> i32 {
    if heads.is_null()
        || nodes.is_null()
        || index >= count
        || count > i32::MAX as usize
        || buckets != BUCKETS
    {
        return -1;
    }
    let (mut hash, mut tone) = (0, 0);
    if !klar_photo(pixels, &mut hash, &mut tone) {
        return -1;
    }
    let table = core::slice::from_raw_parts_mut(heads, BUCKETS);
    let history = core::slice::from_raw_parts(nodes, index);
    match lookup(table, history, hash, tone) {
        Ok(id) => id as i32,
        Err(node) => {
            nodes.add(index).write(node);
            -1
        }
    }
}
#[test]
fn matches_only_representatives() {
    assert_eq!(core::mem::size_of::<PhotoNode>(), 32);
    let mut heads = vec![0; BUCKETS];
    let mut nodes = Vec::new();
    for hash in [0, 255] {
        nodes.push(lookup(&mut heads, &nodes, hash, 0).unwrap_err());
    }
    assert_eq!(lookup(&mut heads, &nodes, 15, 0).ok(), Some(0));
    assert_eq!(lookup(&mut heads, &nodes, 127, 0).ok(), Some(1));
    assert_eq!(lookup(&mut heads, &nodes, 255, 0).ok(), Some(1));
}
