// Stand-alone, deterministic I/O workload. No personal files are inspected.
#[path = "../Core/scan.rs"]
mod scan;
use std::{
    ffi::CString,
    fs::File,
    io::{Read, Write},
    time::Instant,
};
fn main() -> std::io::Result<()> {
    let dir = std::env::temp_dir().join(format!("klar-filter-{}", std::process::id()));
    std::fs::create_dir(&dir)?;
    let mut paths = Vec::new();
    const LEN: usize = 1024 * 1024;
    for n in 0..64 {
        let p = dir.join(n.to_string());
        let mut file = File::create(&p)?;
        file.write_all(&vec![n % 63; LEN])?;
        paths.push(p);
    }
    let mut buf = [0u8; 32768];
    let mut total = 0;
    let start = Instant::now();
    for p in &paths {
        let mut file = File::open(p)?;
        loop {
            let n = file.read(&mut buf)?;
            if n == 0 {
                break;
            }
            total += n;
        }
    }
    println!("Baseline: {} bytes, {:?}", total, start.elapsed());
    let start = Instant::now();
    let mut ids = Vec::new();
    unsafe {
        let idx = scan::klar_index_create();
        for (i, p) in paths.iter().enumerate() {
            let c = CString::new(p.as_os_str().as_encoded_bytes()).unwrap();
            let other = scan::klar_sample(idx, c.as_ptr(), LEN as i64, i as i64, 0);
            assert_ne!(other, -3);
            if other >= 0 {
                ids.push(other);
            }
            if other != -2 {
                ids.push(i as i64);
            }
        }
        scan::klar_index_free(idx);
    }
    assert_eq!(ids, [0, 63]);
    println!(
        "Filter only: {:?}, remaining files {:?}",
        start.elapsed(),
        ids
    );
    println!(
        "Logical bytes with full verification: {}",
        paths.len() * 24576 + ids.len() * LEN
    );
    std::fs::remove_dir_all(dir)
}
