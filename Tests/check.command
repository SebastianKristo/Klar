#!/bin/zsh
set -e
cd "${0:A:h:h}"
mkdir -p .checks
clang -O2 Tests/time.c -o .checks/time
.checks/time
sed 's/@main struct Klar/struct Klar/' Klar.swift > .checks/Views.swift
./Core/build.command
export PATH="/opt/homebrew/bin:$HOME/.cargo/bin:$PATH"
rustc --edition 2021 -O Core/av_worker.rs -o .checks/KlarAV
rustc --edition 2021 --test Tests/core.rs -o .checks/core-tests
.checks/core-tests
rustc --edition 2021 --cfg klar_helper --test Core/fan.rs -o .checks/fantests
.checks/fantests
rustc --edition 2021 --test Core/daily.rs -o .checks/daily-tests
.checks/daily-tests
swiftc -O -import-objc-header Core/scan.h .checks/libklar.a -j 4 -target arm64-apple-macosx14.0 -module-cache-path /private/tmp/klarSwiftCache -parse-as-library $(ls *.swift | grep -v "^Klar.swift$") .checks/Views.swift Tests/Check.swift -o .checks/check
.checks/check
mkdir -p .checks/Klar.iconset
for size in 16 32 128 256 512; do
sips -z $size $size Icon.png --out .checks/Klar.iconset/icon_${size}x${size}.png >/dev/null
sips -z $((size*2)) $((size*2)) Icon.png --out .checks/Klar.iconset/icon_${size}x${size}@2x.png >/dev/null
done
iconutil -c icns .checks/Klar.iconset -o Klar.icns
