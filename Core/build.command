#!/bin/zsh
set -e
cd "${0:A:h:h}"
mkdir -p .checks
export PATH="/opt/homebrew/bin:$HOME/.cargo/bin:$PATH"
rustc --edition 2021 -C opt-level=3 -C panic=abort --crate-type staticlib Core/scan.rs -o .checks/libklar.a
