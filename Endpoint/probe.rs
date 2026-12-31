// Integration hook for Tests/ArchiveProbe.py only, after both metadata
// checks. Never reopen the path to construct a verdict identity.
if matches!(status, 0 | 1) {
    let id = stamp(&m);
    unsafe {
        assert!(verdict::klar_verdict(&id, status));
        assert_eq!(verdict::klar_deny_exec(&id), status == 1);
        let mut changed = id;
        changed[4] ^= 1;
        assert!(!verdict::klar_deny_exec(&changed));
    }
    eprintln!("verified decision {status}");
}
