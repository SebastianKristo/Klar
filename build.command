#!/bin/zsh
set -e
cd "${0:A:h}"
app=Klar.app/Contents
mkdir -p $app/{MacOS,Resources}
cp Info.plist $app/
cp Sounds/*.wav $app/Resources/
export PATH="/opt/homebrew/bin:$HOME/.cargo/bin:$PATH"
MACOSX_DEPLOYMENT_TARGET=14.0 rustc --edition 2021 -O Core/av_worker.rs -o $app/MacOS/KlarAV
codesign --force -s - $app/MacOS/KlarAV
MACOSX_DEPLOYMENT_TARGET=14.0 rustc --edition 2021 --cfg klar_helper -O Core/fan.rs -o $app/MacOS/KlarFan
codesign --force -s - $app/MacOS/KlarFan
export KLAR_FAN_HASH=$(/usr/bin/openssl dgst -sha256 -r $app/MacOS/KlarFan | /usr/bin/cut -d ' ' -f 1)
test "${#KLAR_FAN_HASH}" = 64
./Core/build.command
swiftc -O -import-objc-header Core/scan.h .checks/libklar.a -j 4 -target arm64-apple-macosx14.0 -module-cache-path /private/tmp/klarSwiftCache -parse-as-library *.swift -o $app/MacOS/Klar
if [[ -f Klar.icns ]]; then cp Klar.icns $app/Resources/; fi
mkdir -p $app/Library/LaunchAgents
cp Core/no.local.klar.daily.plist $app/Library/LaunchAgents/
export PATH="/opt/homebrew/bin:$HOME/.cargo/bin:$PATH"
MACOSX_DEPLOYMENT_TARGET=14.0 rustc --edition 2021 -O Core/daily.rs -o $app/MacOS/KlarDaily
codesign --force -s - $app/MacOS/KlarDaily
codesign --force -s - Klar.app
