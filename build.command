#!/bin/zsh
set -e
cd "${0:A:h}"
app=Klar.app/Contents
sign=(-s -)
worker_flags=()
if [[ -n "${KLAR_DIST_APP:-}" ]]; then
    [[ -n "${DEVELOPER_ID:-}" && -n "${KLAR_FRAMEWORKS:-}" && -f "$KLAR_FRAMEWORKS/libclamav.12.dylib" ]] || exit 2
    app="$KLAR_DIST_APP/Contents"
    worker_flags=(--cfg klar_distribution)
    sign=(--options runtime --timestamp --sign "$DEVELOPER_ID")
    mkdir -p "$app/Frameworks"
    for library in "$KLAR_FRAMEWORKS"/*.dylib; do
        cp -L "$library" "$app/Frameworks/"
        codesign --force "${sign[@]}" "$app/Frameworks/${library:t}"
    done
fi
mkdir -p $app/{MacOS,Resources}
cp Info.plist $app/
cp Sounds/*.wav $app/Resources/
export PATH="/opt/homebrew/bin:$HOME/.cargo/bin:$PATH"
MACOSX_DEPLOYMENT_TARGET=14.0 rustc --edition 2021 -O "${worker_flags[@]}" Core/av_worker.rs -o $app/MacOS/KlarAV
codesign --force "${sign[@]}" $app/MacOS/KlarAV
MACOSX_DEPLOYMENT_TARGET=14.0 rustc --edition 2021 --cfg klar_helper -O Core/fan.rs -o $app/MacOS/KlarFan
codesign --force "${sign[@]}" $app/MacOS/KlarFan
export KLAR_FAN_HASH=$(/usr/bin/openssl dgst -sha256 -r $app/MacOS/KlarFan | /usr/bin/cut -d ' ' -f 1)
test "${#KLAR_FAN_HASH}" = 64
./Core/build.command
swiftc -O -import-objc-header Core/scan.h .checks/libklar.a -j "${KLAR_BUILD_JOBS:-4}" -target arm64-apple-macosx14.0 -module-cache-path /private/tmp/klarSwiftCache -parse-as-library *.swift -o $app/MacOS/Klar
if [[ -f Klar.icns ]]; then cp Klar.icns $app/Resources/; fi
mkdir -p $app/Library/LaunchAgents
cp Core/no.local.klar.daily.plist $app/Library/LaunchAgents/
export PATH="/opt/homebrew/bin:$HOME/.cargo/bin:$PATH"
MACOSX_DEPLOYMENT_TARGET=14.0 rustc --edition 2021 -O Core/daily.rs -o $app/MacOS/KlarDaily
codesign --force "${sign[@]}" $app/MacOS/KlarDaily
codesign --force "${sign[@]}" "${app:h}"
