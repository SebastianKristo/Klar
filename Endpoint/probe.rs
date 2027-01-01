// Integration hook for Tests/ArchiveProbe.py only, after both metadata
// checks. Never reopen the path to construct a verdict identity.
if matches!(status, 0 | 1) {
    let id = stamp(&m);
    unsafe {
        // Feed an uncached file identity through the actual descriptor scanner.
        let token=name.as_bytes();
        let decision=verdict::inspect::klar_exec_inspect(token.as_ptr(),token.len(),&id,Some(host::scan_fd));
        assert_eq!(decision,status);
        assert_eq!(verdict::inspect::klar_exec_inspect(token.as_ptr(),token.len(),&[0;5],Some(host::scan_fd)),3);
        assert_eq!(verdict::klar_deny_exec(&id), status == 1);
        let mut changed = id;
        changed[4] ^= 1;
        assert!(!verdict::klar_deny_exec(&changed));
    }
    eprintln!("verified decision {status}");
}
