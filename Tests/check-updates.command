#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .checks
sed -n '1,2p;/^struct KlarRelease:/,/^}/p' Update.swift > .checks/Release.swift
./Core/build.command
swiftc -import-objc-header Core/scan.h .checks/libklar.a -parse-as-library -module-cache-path /private/tmp/klarSwiftCache .checks/Release.swift Tests/UpdateCheck.swift -o .checks/checkupdate
.checks/checkupdate
