// Shared event classification. A flag means "inspect", never a malware verdict.
// 1 active content, 2 container/document, 4 persistence, 8 disguised filename.
fn one(s: &[u8], set: &[&[u8]]) -> bool {
    set.iter().any(|e| s.eq_ignore_ascii_case(e))
}
fn flags(path: &[u8]) -> u32 {
    let mut result = 0;
    let mut file: &[u8] = b"";
    for component in path.split(|c| matches!(c, b'/' | b'\\')) {
        if one(
            component,
            &[b".Klar-Karantene", b"$Recycle.Bin", b".Trash", b".Trashes"],
        ) {
            return 0;
        }
        if one(
            component,
            &[
                b"LaunchAgents",
                b"PrivilegedHelperTools",
                b"StartupItems",
                b"QuickLook",
                b"Services",
                b"Input Methods",
                b"SystemExtensions",
                b"LaunchDaemons",
                b"Startup",
                b"LoginItems",
                b"Extensions",
                b"MacOS",
            ],
        ) {
            result |= 4;
        }
        file = component;
    }
    if one(
        file,
        &[
            b".zshrc",
            b".zprofile",
            b".zshenv",
            b".bash_profile",
            b".bashrc",
            b".profile",
            b"autorun.inf",
            b"Microsoft.PowerShell_profile.ps1",
        ],
    ) {
        result |= 4;
    }
    let mut parts = file.rsplit(|c| *c == b'.');
    let ext = parts.next().unwrap_or_default();
    if let Some(inner) = parts.next() {
        if one(
            ext,
            &[
                b"exe",
                b"cpl",
                b"pif",
                b"msc",
                b"msixbundle",
                b"appx",
                b"appxbundle",
                b"wsf",
                b"wsh",
                b"ws",
                b"sct",
                b"chm",
                b"vba",
                b"ps1xml",
                b"psd1",
                b"osascript",
                b"scptd",
                b"kext",
                b"plugin",
                b"bundle",
                b"xpc",
                b"action",
                b"fish",
                b"rb",
                b"pl",
                b"swift",
                b"webloc",
                b"ipa",
                b"com",
                b"dll",
                b"sys",
                b"msi",
                b"msix",
                b"scr",
                b"bat",
                b"cmd",
                b"js",
                b"jse",
                b"vbs",
                b"vbe",
                b"ps1",
                b"psm1",
                b"hta",
                b"lnk",
                b"url",
                b"reg",
                b"jar",
                b"sh",
                b"bash",
                b"zsh",
                b"command",
                b"scpt",
                b"applescript",
                b"py",
                b"dylib",
                b"pkg",
                b"mpkg",
                b"mobileconfig",
                b"workflow",
                b"so",
            ],
        ) {
            result |= 1;
            if parts.next().is_some()
                && one(
                    inner,
                    &[
                        b"pdf", b"txt", b"jpg", b"jpeg", b"png", b"doc", b"docx", b"xlsx", b"mp4",
                        b"gif", b"csv", b"zip", b"html", b"mov", b"mp3", b"heic", b"rtf",
                    ],
                )
            {
                result |= 8;
            }
        }
        if one(
            ext,
            &[
                b"zip", b"gz", b"tar", b"7z", b"rar", b"bz2", b"xz", b"iso", b"dmg", b"img",
                b"xpi", b"crx", b"3mf", b"pdf", b"eml", b"doc", b"docx", b"docm", b"xls", b"xlsx",
                b"xlsm", b"ppt", b"pptx", b"pptm", b"rtf", b"dotm", b"xltm", b"xlam", b"ppam",
                b"potm", b"cab", b"vhd", b"vhdx",
            ],
        ) {
            result |= 2;
        }
    }
    if file
        .windows(3)
        .any(|v| matches!(v, [0xe2, 0x80, 0xaa..=0xae] | [0xe2, 0x81, 0xa6..=0xa9]))
    {
        result |= 8
    }
    result
}
#[no_mangle]
pub unsafe extern "C" fn klar_guard_flags(p: *const u8, n: usize) -> u32 {
    if p.is_null() || n > 131072 {
        return 0;
    }
    flags(core::slice::from_raw_parts(p, n))
}
#[test]
fn event_policy() {
    assert_eq!(flags(b"/tmp/photo.JPG.EXE"), 9);
    assert_eq!(flags(br"C:\ProgramData\Startup\a.lnk"), 5);
    assert_eq!(flags(b"/Library/LaunchAgents/x.plist"), 4);
    assert_eq!(flags(b"/Applications/Test.app/Contents/MacOS/Test"), 4);
    assert_eq!(flags(b"test.PPTM"), 2);
    assert_eq!(flags("a\u{202e}fdp".as_bytes()), 8);
    for s in [
        "text.txt",
        "lib.log",
        "/tmp/.Klar-Karantene/file.zip",
        "setup.exe.part",
    ] {
        assert_eq!(flags(s.as_bytes()), 0)
    }
}

// Earlier deadlines for startup changes and active content. A fresh write
// restarts the quiet period. Age ordering limits starvation under heavy load.
#[no_mangle]
pub extern "C" fn klar_guard_delay(flags: u32) -> u32 {
    if flags & 8 != 0 {
        350
    } else if flags & 4 != 0 {
        500
    } else if flags & 1 != 0 {
        800
    } else if flags & 2 != 0 {
        1500
    } else {
        2000
    }
}
#[test]
fn deadline_policy() {
    assert_eq!(klar_guard_delay(flags(b"Report.csv.CPL")), 350);
    assert_eq!(klar_guard_delay(flags(b"/Users/test/.zprofile")), 500);
    assert_eq!(klar_guard_delay(flags(b"script.wsf")), 800);
    assert_eq!(klar_guard_delay(flags(b"data.xlam")), 1500);
    assert_eq!(klar_guard_delay(flags(b"notes.txt")), 2000);
}
