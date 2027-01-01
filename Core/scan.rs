use std::{
    ffi::{c_char, CStr, OsStr},
    fs,
    os::unix::ffi::OsStrExt,
    path::PathBuf,
};

#[cfg(target_os="macos")]
mod bulk;

/// The caller owns both pointers for the duration of this synchronous call.
/// No file contents are opened. Hidden entries and symlinks match Klar's default walk.
#[no_mangle]
pub unsafe extern "C" fn klar_size(
    path: *const c_char,
    errors: *mut i64,
    stop: extern "C" fn() -> bool,
) -> i64 {
    klar_size_report(path,errors,stop,std::ptr::null_mut(),None)
}
#[no_mangle]
pub unsafe extern "C" fn klar_size_report(
    path:*const c_char, errors:*mut i64, stop:extern "C" fn()->bool,
    context:*mut std::ffi::c_void,
    report:Option<extern "C" fn(*mut std::ffi::c_void,*const u8,usize,i32)>
)->i64{
    if path.is_null() || errors.is_null() {
        return -1;
    }
    let root = PathBuf::from(OsStr::from_bytes(CStr::from_ptr(path).to_bytes()));
    let mut stack = vec![root];
    let mut total = 0i64;
    let mut missed = 0;
    #[cfg(target_os="macos")]
    let mut buffer=vec![0u8;65536];
    #[cfg(target_os="macos")]
    let mut split=false;
    while let Some(dir) = stack.pop() {
        if stop() {
            return -1;
        }
        #[cfg(target_os="macos")]
        {
            let original=stack.len();
            if let Some(bytes)=bulk::directory(&dir,&mut stack,&mut buffer,||stop()){
                if bytes<0{return -1}
                total=total.saturating_add(bytes);
                if !split && stack.len()>=64 {
                    split=true;
                    let Some(extra)=bulk::wide(&mut stack,stop) else{return -1};
                    total=total.saturating_add(extra);
                }
                continue;
            }
            // Retry only this directory via the portable walk on unsupported volumes.
            stack.truncate(original);
        }
        let mut failed=|error:std::io::Error|{
            missed+=1;
            if let Some(callback)=report {
                let bytes=dir.as_os_str().as_bytes();
                callback(context,bytes.as_ptr(),bytes.len(),error.raw_os_error().unwrap_or(0));
            }
        };
        match dir.symlink_metadata() {
            Ok(m) if !m.is_dir()=>continue,
            Ok(_)=>{},
            Err(e)=>{failed(e);continue}
        }
        let entries=match fs::read_dir(&dir){
            Ok(entries)=>entries,
            Err(e)=>{failed(e);continue}
        };
        for (index, item) in entries.enumerate() {
            if index % 128 == 0 && stop() {
                return -1;
            }
            let e=match item {Ok(e)=>e,Err(error)=>{failed(error);continue}};
            if e.file_name().as_bytes().first() == Some(&b'.') {
                continue;
            }
            // Directory type comes from readdir on APFS. The stack rechecks
            // with symlink_metadata immediately before entering a directory.
            if e.file_type().is_ok_and(|t| t.is_dir()) {
                stack.push(e.path());
                continue;
            }
            match e.metadata() {
                Ok(m) if m.is_dir() => stack.push(e.path()),
                Ok(m) if m.is_file() => total = total.saturating_add(m.len() as i64),
                Err(error) => failed(error),
                _ => {}
            }
        }
    }
    *errors = missed;
    total
}

use std::{
    collections::HashMap,
    hash::{DefaultHasher, Hasher},
    os::unix::fs::{FileExt, OpenOptionsExt},
};

#[derive(Default)]
pub struct KlarIndex {
    heads: Vec<u32>,
    photos: Vec<photos::PhotoNode>,
    ids: Vec<i64>,
    samples: HashMap<(i64, u64), i64>,
}
#[no_mangle]
pub extern "C" fn klar_index_create() -> *mut KlarIndex {
    Box::into_raw(Box::default())
}
#[no_mangle]
pub unsafe extern "C" fn klar_index_free(index: *mut KlarIndex) {
    if !index.is_null() {
        drop(Box::from_raw(index))
    }
}
// Five disjoint bands guarantee at least one identical band for <=4 bit differences.
// Only representatives are indexed. Resolve ties by earliest source index.
impl KlarIndex {
    #[cfg(test)]
    pub fn image(&mut self, h: u64, id: i64) -> i64 { self.photo(h,0,id) }
    fn photo(&mut self,h:u64,tone:u32,id:i64)->i64 {
        if self.heads.is_empty(){self.heads.resize(photos::BUCKETS,0)}
        match photos::lookup(&mut self.heads,&self.photos,h,tone){
            Ok(n)=>self.ids[n],
            Err(node)=>{
                self.photos.push(node);
                self.ids.push(id);
                -1
            }
        }
    }
}
/// pixels points to a 9 by 8 grayscale bitmap, synchronously borrowed.
#[no_mangle]
pub unsafe extern "C" fn klar_image(index: *mut KlarIndex, pixels: *const u8, id: i64) -> i64 {
    let(mut h,mut tone)=(0,0);
    if index.is_null() || !photos::klar_photo(pixels,&mut h,&mut tone){return -1}
    (*index).photo(h,tone,id)
}
/// Sample only large same-sized files. This is a negative filter, never proof of equality.
/// -3 unreadable, -2 unique so far, -1 send to full digest, >=0 first candidate to include.
#[no_mangle]
pub unsafe extern "C" fn klar_sample(
    index: *mut KlarIndex,
    path: *const c_char,
    size: i64,
    id: i64,
    flags: i32,
) -> i64 {
    if size <= 131072 {
        return -1;
    }
    let name = OsStr::from_bytes(CStr::from_ptr(path).to_bytes());
    let Ok(f) = fs::OpenOptions::new()
        .read(true)
        .custom_flags(flags)
        .open(name)
    else {
        return -3;
    };
    let Ok(m) = f.metadata() else { return -3 };
    if !m.is_file() || m.len() != size as u64 {
        return -3;
    }
    let mut hash = DefaultHasher::new();
    let mut buffer = [0; 8192];
    for slot in 0..3 {
        let off=insights::klar_offset(size,slot) as u64;
        if f.read_exact_at(&mut buffer, off).is_err() {
            return -3;
        }
        hash.write(&buffer);
    }
    let map = &mut (*index).samples;
    let key = (size, hash.finish());
    match map.entry(key) {
        std::collections::hash_map::Entry::Vacant(slot) => { slot.insert(id); -2 }
        std::collections::hash_map::Entry::Occupied(mut slot) => slot.insert(-1),
    }
}
mod watch;
mod projects;

mod capacity;
mod prism;
mod insights;
mod memory;
mod photos;
pub use insights::klar_rate;
#[cfg(test)]
#[test]
fn network_rates() {
    assert_eq!(klar_rate(1000, 1501, 2.0), 251);
    assert_eq!(klar_rate(500, 12, 0.5), 0);
    assert_eq!(klar_rate(0, 12, 0.0), 0);
    assert_eq!(klar_rate(0, 12, f64::NAN), 0);
}
mod visual;
mod files;

// Assign helpers to the closest GUI ancestor. Stop at missing parents or cycles.
#[no_mangle]
pub unsafe extern "C" fn klar_owners(pids:*const i32,parents:*const i32,n:usize,roots:*const i32,count:usize,result:*mut i32){
    if n==0||count==0||pids.is_null()||parents.is_null()||roots.is_null()||result.is_null(){return}
    let p=std::slice::from_raw_parts(pids,n);
    let map:HashMap<_,_>=p.iter().copied().zip(std::slice::from_raw_parts(parents,n).iter().copied()).collect();
    let apps:std::collections::HashSet<_>=std::slice::from_raw_parts(roots,count).iter().copied().collect();
    for (i,&pid) in p.iter().enumerate(){
        let mut current=pid;
        let mut owner=0;
        for _ in 0..64 {
            if current<=1{break}
            if apps.contains(&current){owner=current;break}
            current=match map.get(&current){Some(&v)=>v,None=>break};
        }
        result.add(i).write(owner)
    }
}
#[test]
fn app_owners(){
    let mut out=[0;6];
    unsafe{klar_owners([3,4,5,6,7,8].as_ptr(),[1,3,4,5,8,7].as_ptr(),6,[3,6].as_ptr(),2,out.as_mut_ptr())}
    assert_eq!(out,[3,3,3,6,0,0]);
}

mod smc;
mod fan_session;
mod power;
mod dashboard;
mod fan_policy;
mod guard;
mod av_wire;
mod schedule;

/// Check only a previously denied directory. Do not treat missing paths,
/// replaced symlinks or a failed first directory read as restored access.
#[no_mangle]
pub unsafe extern "C" fn klar_directory_access(path: *const c_char) -> u32 {
    use std::io::ErrorKind;
    if path.is_null() { return 0; }
    let p = std::path::Path::new(OsStr::from_bytes(CStr::from_ptr(path).to_bytes()));
    if !p.is_absolute() { return 0; }
    let check = || -> std::io::Result<bool> {
        use std::os::unix::fs::MetadataExt;
        let before = fs::symlink_metadata(p)?;
        if !before.is_dir() { return Ok(false); }
        fs::read_dir(p)?.next().transpose()?;
        let after = fs::symlink_metadata(p)?;
        Ok(after.is_dir() && before.dev()==after.dev() && before.ino()==after.ino())
    };
    match check() {
        Ok(true) => 1,
        Err(e) if e.kind()==ErrorKind::PermissionDenied => 2,
        Err(e) if e.kind()==ErrorKind::NotFound => 3,
        _ => 0,
    }
}
