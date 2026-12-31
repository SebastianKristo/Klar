#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
version=$(python3 - <<'PYVERSION'
import plistlib,xml.etree.ElementTree as ET
mac=plistlib.load(open("Info.plist","rb"))["CFBundleShortVersionString"]
windows=ET.parse("Windows/Klar.csproj").findtext(".//Version")
print(max([mac,windows],key=lambda v: tuple(map(int,v.split(".")))))
PYVERSION
)
tag="v$version"
repo=SebastianKristo/Klar
[[ "$1" == "--publish-$tag" ]]
[[ -z "$(git status --porcelain --untracked-files=no)" ]]
commit=$(git rev-parse HEAD)
[[ "$(gh api "repos/$repo/commits/main" --jq .sha)" == "$commit" ]]
./sign-updates.command
export KLAR_TEST_FEED="$PWD/.."
./Tests/check-updates.command
rustc --edition 2021 Core/portable.rs --crate-type cdylib -O -o .checks/libklar_core.dylib
export DYLD_LIBRARY_PATH="$PWD/.checks"
dotnet run --project WindowsTests/Check.csproj
gh release create "$tag" --repo "$repo" --target "$commit" --title "Klar $version" --generate-notes --draft ../Klar-Mac.{json,zip} ../Klar-Windows-x64.{json,zip}
gh release edit "$tag" --repo "$repo" --draft=false --latest
