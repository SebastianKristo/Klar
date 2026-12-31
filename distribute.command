#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
if [[ "${1:-}" != "--submit-to-apple" || -z "${DEVELOPER_ID:-}" || -z "${NOTARY_PROFILE:-}" ]]; then
  echo 'Krever DEVELOPER_ID, NOTARY_PROFILE og --submit-to-apple. Sender en signert kopi av Klar til Apple for notarisering.'
  exit 2
fi
security find-identity -v -p codesigning | grep -F -- "$DEVELOPER_ID" | grep -F "Developer ID Application:" >/dev/null
if [[ ! -f "${KLAR_FRAMEWORKS:-}/libclamav.12.dylib" ]]; then
  echo 'Sett KLAR_FRAMEWORKS til kontrollerte, selvstendige ClamAV-biblioteker.'
  exit 2
fi
mkdir -p .checks
work=$(mktemp -d "$PWD/.checks/release.XXXXXX")
KLAR_DIST_APP="$work/Klar.app" ./build.command
python3 Tests/ColdStart.py "$work/Klar.app/Contents/MacOS/KlarAV"
cd "$work"
codesign --verify --strict --deep Klar.app
ditto -c -k --keepParent Klar.app submit.zip
xcrun notarytool submit submit.zip --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple Klar.app
xcrun stapler validate Klar.app
spctl --assess --type execute Klar.app
ditto -c -k --keepParent Klar.app Klar-distribusjon.zip
echo "$work/Klar-distribusjon.zip"
