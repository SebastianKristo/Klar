#!/bin/zsh
# Run from a checkout with the v4.1.0 tag available.
set -eu
cd "${0:A:h:h}"
work=$(mktemp -d)
trap 'rm -f "$work"/{base.rs,new.rs,main.rs,measure}; rmdir "$work"' EXIT
git show v4.1.0:Core/files.rs | sed '/^#\[no_mangle\]/d' > "$work/base.rs"
cp Core/files.rs "$work/new.rs"
cat > "$work/main.rs" <<'RS'
#![allow(dead_code)]
mod base;
mod new;
use std::time::Instant;
fn main() {
    let sizes: Vec<i64> = (0..500_000i64).map(|i| (i * 7919 % 300_000) * 16).collect();
    let n = sizes.len();
    let mut scratch = vec![0; n];
    let mut outputs = [scratch.clone(), scratch.clone()];
    let mut times = [vec![], vec![]];
    let functions = [base::klar_groups, new::klar_groups];
    for round in 0..18 {
        for i in [round % 2, 1 - round % 2] {
            let start = Instant::now();
            let count = unsafe {
                functions[i](sizes.as_ptr(), n, outputs[i].as_mut_ptr(), scratch.as_mut_ptr())
            };
            times[i].push(start.elapsed());
            assert_eq!(count, 399_998);
        }
        assert_eq!(outputs[0][..399_998], outputs[1][..399_998]);
    }
    let bytes: i64 = outputs[0][..399_998].iter().map(|i| sizes[*i as usize]).sum();
    println!("399998 candidates, {bytes} bytes");
    for (label, mut samples) in ["4.1.0", "current"].into_iter().zip(times) {
        samples.sort_unstable();
        let median = (samples[8] + samples[9]) / 2;
        println!("{label} median {median:?}");
    }
}
RS
rustc --edition 2021 -O "$work/main.rs" -o "$work/measure"
"$work/measure"
