// Single-purpose, short-lived UAC helper. No user input, app DLLs or persistent settings.
#![no_std]
#![no_main]
#[repr(C)]
struct TokenPrivileges {
    count: u32,
    luid: [u32;2],
    attributes: u32,
}
#[link(name = "kernel32", kind = "raw-dylib")]
extern "system" {
    fn GetCurrentProcess() -> isize;
    fn GetLastError() -> u32;
    fn SetSystemFileCacheSize(min: usize, max: usize, flags: u32) -> i32;
    fn ExitProcess(code: u32) -> !;
}
#[link(name = "advapi32", kind = "raw-dylib")]
extern "system" {
    fn OpenProcessToken(process: isize, access: u32, token: *mut isize) -> i32;
    fn LookupPrivilegeValueW(system: *const u16, name: *const u16, luid: *mut u32) -> i32;
    fn AdjustTokenPrivileges(
        token: isize,
        disable: i32,
        state: *const TokenPrivileges,
        len: u32,
        prev: *mut u8,
        returned: *mut u32,
    ) -> i32;
}
#[panic_handler]
fn panic(_: &core::panic::PanicInfo) -> ! {
    unsafe { ExitProcess(1) }
}
#[no_mangle]
pub unsafe extern "system" fn klar_start() -> ! {
    let mut token = 0;
    let mut p = TokenPrivileges {
        count: 1,
        luid:[0;2],
        attributes: 2,
    };
    let name = (*b"SeIncreaseQuotaPrivilege\0").map(u16::from);
    if OpenProcessToken(GetCurrentProcess(), 0x20, &mut token) == 0
        || LookupPrivilegeValueW(core::ptr::null(), name.as_ptr(), p.luid.as_mut_ptr()) == 0
        || AdjustTokenPrivileges(
            token,
            0,
            &p,
            0,
            core::ptr::null_mut(),
            core::ptr::null_mut(),
        ) == 0
        || GetLastError() != 0
    {
        ExitProcess(2)
    }
    if SetSystemFileCacheSize(usize::MAX, usize::MAX, 0) == 0 {
        ExitProcess(3)
    }
    ExitProcess(0)
}
