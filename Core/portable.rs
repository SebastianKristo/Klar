// Pure computation only. No initialization or persistent state in the Windows DLL.
#![cfg_attr(windows, no_std)]
mod capacity;
mod prism;
mod insights;
mod memory;
mod photos;
mod visual;
#[cfg(windows)]
#[no_mangle]
pub static _fltused: i32 = 0;
#[cfg(windows)]
#[panic_handler]
fn abort(_: &core::panic::PanicInfo) -> ! {
    unsafe { core::arch::asm!("ud2", options(noreturn)) }
}
mod files;

// Include the CRT import in the generated import library for optimizer-generated clears.
#[cfg(windows)]
#[link(name = "msvcrt", kind = "raw-dylib")]
extern "C" {
    fn memcpy(dst: *mut u8, src: *const u8, n: usize) -> *mut u8;
    fn memset(dst: *mut u8, value: i32, len: usize) -> *mut u8;
}
#[cfg(windows)]
#[used]
static CLEAR: unsafe extern "C" fn(*mut u8, i32, usize) -> *mut u8 = memset;
mod dashboard;
mod power;
mod av;
mod guard;
mod schedule;

#[cfg(windows)]
#[link(name = "msvcrt", kind = "raw-dylib")]
extern "C" {
    fn strlen(s:*const u8)->usize;
    fn memcmp(a:*const u8,b:*const u8,n:usize)->i32;
}
#[cfg(windows)]
#[used]
static LENGTH:unsafe extern "C" fn(*const u8)->usize=strlen;
#[cfg(windows)]
#[used]
static COMPARE:unsafe extern "C" fn(*const u8,*const u8,usize)->i32=memcmp;
#[cfg(windows)]
#[used]
static COPY: unsafe extern "C" fn(*mut u8, *const u8, usize) -> *mut u8 = memcpy;
