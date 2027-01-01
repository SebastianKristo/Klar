#[path = "../Core/scan.rs"]
mod core_scan;
use std::{ffi::CString, fs, os::unix::fs::symlink};
extern "C" fn stop() -> bool {
    true
}
extern "C" fn go() -> bool {
    false
}
#[test]
fn check_tree() {
    let base = std::env::temp_dir().join(format!("klar-rust-test-{}", std::process::id()));
    fs::create_dir(&base).unwrap();
    let folder = base.join("中文 æøå");
    fs::create_dir(&folder).unwrap();
    fs::write(folder.join("file"), b"sample").unwrap();
    fs::write(folder.join(".hidden"), b"skip").unwrap();
    symlink(&base, folder.join("cycle")).unwrap();
    symlink(folder.join("file"), base.join("alias")).unwrap();
    let s = CString::new(base.as_os_str().as_encoded_bytes()).unwrap();
    let mut errors = 0;
    unsafe {
        assert_eq!(core_scan::klar_size(s.as_ptr(), &mut errors, stop), -1);
        assert_eq!(core_scan::klar_size(s.as_ptr(), &mut errors, go), 6);
        assert_eq!(errors, 0);
        fs::remove_dir_all(&base).unwrap();
        assert_eq!(core_scan::klar_size(s.as_ptr(), &mut errors, go), 0);
        assert_eq!(errors, 1);
    }
}
#[test]
fn check_index() {
    let mut ix = core_scan::KlarIndex::default();
    let mut original = 0;
    for n in 0..5000i64 {
        let h = (n as u64).wrapping_mul(0x9e3779b97f4a7c15);
        assert_eq!(ix.image(h, n), -1);
        original = h;
    }
    assert_eq!(
        ix.image(original ^ 1 ^ (1 << 14) ^ (1 << 27) ^ (1 << 42), 5001),
        4999
    );
    assert_eq!(ix.image(original ^ 31, 5002), -1);
}

#[test]
fn wide_tree_exact_counts() {
    let base=std::env::temp_dir().join(format!("klar-wide-{}",std::process::id()));
    fs::create_dir(&base).unwrap();
    for i in 0..128 {
        let d=base.join(i.to_string()).join("nested");
        fs::create_dir_all(&d).unwrap();
        fs::write(d.join("bytes"),vec![1;i+1]).unwrap();
        fs::write(d.join(".ignore"),b"hidden").unwrap();
        symlink(&base,d.join("cycle")).unwrap();
    }
    let path=CString::new(base.as_os_str().as_encoded_bytes()).unwrap();
    let mut errors=0;
    let size=unsafe{core_scan::klar_size(path.as_ptr(),&mut errors,go)};
    fs::remove_dir_all(base).unwrap();
    assert_eq!((size,errors),(8256,0));
}

#[test]
fn directory_retest_distinguishes_missing_and_replaced_paths() {
    use std::os::unix::ffi::OsStrExt;
    let root = std::env::temp_dir().join(format!("klar-retest-{}",std::process::id()));
    fs::create_dir(&root).unwrap();
    let check = |p:&std::path::Path| {
        let c=CString::new(p.as_os_str().as_bytes()).unwrap();
        unsafe {core_scan::klar_directory_access(c.as_ptr())}
    };
    assert_eq!(check(&root),1);
    let child=root.join("child");
    assert_eq!(check(&child),3);
    fs::write(&child,b"test").unwrap();
    assert_eq!(check(&child),0);
    assert_eq!(check(&root),1);
    symlink(&root,root.join("link")).unwrap();
    assert_eq!(check(&root.join("link")),0);
    fs::remove_dir_all(root).unwrap();
}
