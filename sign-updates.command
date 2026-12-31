#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
key="$HOME/Library/Application Support/KlarRelease/signing.pem"
pub=$(openssl ec -in "$key" -pubout -outform DER 2>/dev/null | base64)
[[ "$pub" == "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAED/r8TsPZ2SyBjkkJ/DRSVvGClYD6IoYXQA8e2YO7oe/fIvMiyJ3RGpD1Wqk4tOzRwNCzKYNae9rTs0ImUXa3zw==" ]] || exit 1
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
windows=$(sed -n "s@.*<Version>\([0-9.]*\)</Version>.*@\1@p" Windows/Klar.csproj)
cd ..
for name in Klar-Mac Klar-Windows-x64; do
  if [[ "$name" == Klar-Windows-x64 ]]; then version="$windows"; [[ "$(unzip -p "$name.zip" Klar.version | tr -d '\r\n')" == "$version" ]]; fi
  unzip -tq "$name.zip"
  hash=$(shasum -a 256 "$name.zip" | cut -d' ' -f1)
  signature=$(printf '%s\n%s\n%s' "$name" "$version" "$hash" | openssl dgst -sha256 -sign "$key" | base64)
  tmp=$(mktemp "./$name.json.XXXXXX")
  printf '{"platform":"%s","version":"%s","sha256":"%s","signature":"%s"}\n' "$name" "$version" "$hash" "$signature" > "$tmp"
  chmod 644 "$tmp"
  mv "$tmp" "$name.json"
done
