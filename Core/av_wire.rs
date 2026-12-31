// The worker uses hex for paths so spaces, tabs and newlines round-trip.
// All buffers are owned by the caller and must not overlap.
#[no_mangle]
pub unsafe extern "C" fn klar_av_hex(
    src: *const u8,
    n: usize,
    dst: *mut u8,
    cap: usize,
    decode: bool,
) -> bool {
    if src.is_null()
        || dst.is_null()
        || n == 0
        || n > isize::MAX as usize / 2
        || (if decode {
            n % 2 != 0 || cap != n / 2
        } else {
            cap != 2 * n
        })
    {
        return false;
    }
    let input = std::slice::from_raw_parts(src, n);
    let output = std::slice::from_raw_parts_mut(dst, cap);
    if decode {
        for (pair, byte) in input.chunks_exact(2).zip(output) {
            let Some(a) = (pair[0] as char).to_digit(16) else {
                return false;
            };
            let Some(b) = (pair[1] as char).to_digit(16) else {
                return false;
            };
            *byte = (a * 16 + b) as u8;
            if *byte == 0 {
                return false;
            }
        }
    } else {
        const TABLE: &[u8] = b"0123456789abcdef";
        for (&byte, pair) in input.iter().zip(output.chunks_exact_mut(2)) {
            pair[0] = TABLE[(byte >> 4) as usize];
            pair[1] = TABLE[(byte & 15) as usize];
        }
    }
    true
}

#[test]
fn path_protocol() {
    let path = "a b\næ/文".as_bytes();
    let mut encoded = vec![0; path.len() * 2];
    let mut decoded = vec![0; path.len()];
    unsafe {
        assert!(klar_av_hex(
            path.as_ptr(),
            path.len(),
            encoded.as_mut_ptr(),
            encoded.len(),
            false
        ));
        assert!(klar_av_hex(
            encoded.as_ptr(),
            encoded.len(),
            decoded.as_mut_ptr(),
            decoded.len(),
            true
        ));
        assert_eq!(path, decoded);
        for bad in [b"00".as_slice(), b"gg", b"1"] {
            assert!(!klar_av_hex(
                bad.as_ptr(),
                bad.len(),
                decoded.as_mut_ptr(),
                1,
                true
            ));
        }
        assert!(!klar_av_hex(
            path.as_ptr(),
            path.len(),
            encoded.as_mut_ptr(),
            1,
            false
        ));
    }
}
