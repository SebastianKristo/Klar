#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p .checks
sed 's/@main struct Klar/struct Klar/' Klar.swift > .checks/NavigationViews.swift
swiftc -import-objc-header Core/scan.h .checks/libklar.a -j 2 -parse-as-library $(ls *.swift | grep -v "^Klar.swift$") .checks/NavigationViews.swift Tests/Navigation.swift -o .checks/navigation
.checks/navigation
