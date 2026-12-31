#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
version=$(python3 - <<'PYVERSION'
import plistlib,xml.etree.ElementTree as ET
mac=plistlib.load(open("Info.plist","rb"))["CFBundleShortVersionString"]
windows=ET.parse("Windows/Klar.csproj").findtext(".//Version")
if mac != windows: raise SystemExit("Mac og Windows har ulik versjon.")
print(mac)
PYVERSION
)
tag="v$version"
repo=SebastianKristo/Klar
[[ "$1" == "--publish-$tag" ]]
[[ -z "$(git status --porcelain --untracked-files=no)" ]]
commit=$(git rev-parse HEAD)
[[ "$(gh api "repos/$repo/commits/main" --jq .sha)" == "$commit" ]]
# Require the exact Windows archive verified by Bygg.ps1 -Distribution.
[[ "${KLAR_WINDOWS_SHA256:-}" =~ '^[[:xdigit:]]{64}$' ]] || { echo "Mangler kontrollsum fra Windows-signering."; exit 2; }
[[ "$(shasum -a 256 ../Klar-Windows-x64.zip | cut -d' ' -f1)" == "${KLAR_WINDOWS_SHA256:l}" ]]
mkdir -p .checks
work=$(mktemp -d "$PWD/.checks/verify.XXXXXX")
ditto -x -k ../Klar-Mac.zip "$work"
[[ "${KLAR_TEAM_ID:-}" =~ '^[A-Z0-9]{10}$' ]] || { echo "Mangler KLAR_TEAM_ID."; exit 2; }
codesign --verify --strict --deep -R="anchor apple generic and identifier \"no.local.klar\" and certificate leaf[subject.OU] = \"$KLAR_TEAM_ID\"" "$work/Klar.app"
xcrun stapler validate "$work/Klar.app"
spctl --assess --type execute "$work/Klar.app"
[[ "$(plutil -extract CFBundleShortVersionString raw "$work/Klar.app/Contents/Info.plist")" == "$version" ]]
./sign-updates.command
export KLAR_TEST_FEED="$PWD/.."
./Tests/check-updates.command
rustc --edition 2021 Core/portable.rs --crate-type cdylib -O -o .checks/libklar_core.dylib
export DYLD_LIBRARY_PATH="$PWD/.checks"
dotnet run --project WindowsTests/Check.csproj
gh release create "$tag" --repo "$repo" --target "$commit" --title "Klar $version" --generate-notes --draft ../Klar-Mac.{json,zip} ../Klar-Windows-x64.{json,zip}
gh release edit "$tag" --repo "$repo" --draft=false --latest
