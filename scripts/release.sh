#!/bin/zsh
# Makes build/LordMouse-<version>.dmg for a GitHub release.
#
# Needs a Developer ID Application certificate. Pick one with SIGN_ID="Developer ID Application: …" if you have several.
# Notarizes when a notarytool profile is saved on this Mac. Save one once with:
#   xcrun notarytool store-credentials lordmouse --apple-id YOU@EXAMPLE.COM --team-id TEAMID
# (it asks for an app-specific password from account.apple.com). Use NOTARY_PROFILE to pick another name.
set -euo pipefail
cd "${0:a:h}/.."
id="${SIGN_ID:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')}"
[[ -n "$id" ]] || { echo "No Developer ID Application certificate found. Release builds must be signed with one."; exit 1; }
SIGN_ID="$id" ./scripts/build-app.sh

version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
app=build/LordMouse.app
dmg=build/LordMouse-$version.dmg
profile="${NOTARY_PROFILE:-lordmouse}"
notarize=0
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 && notarize=1

if (( notarize )); then
  echo "Notarizing the app…"
  ditto -c -k --keepParent "$app" build/notarize.zip
  xcrun notarytool submit build/notarize.zip --keychain-profile "$profile" --wait
  xcrun stapler staple "$app"
fi

echo "Making $dmg…"
stage=$(mktemp -d)
ditto "$app" "$stage/LordMouse.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname LordMouse -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dmg" >/dev/null 2> >(grep -v deprecated >&2)
codesign --sign "$id" --timestamp "$dmg"

if (( notarize )); then
  echo "Notarizing the disk image…"
  xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose "$dmg"
else
  echo
  echo "NOT NOTARIZED: no notarytool profile named \"$profile\" on this Mac."
  echo "macOS will refuse to open this download on other Macs. Save a profile (see the top of this script) and run it again."
fi
# The website's download button links to releases/latest/download/LordMouse.dmg,
# so every release also carries a copy under that fixed name.
cp "$dmg" build/LordMouse.dmg
echo
echo "$(shasum -a 256 "$dmg" | cut -d' ' -f1)  $(basename "$dmg")"
echo
echo "Publish with:"
echo "  gh release create v$version \"$dmg\" build/LordMouse.dmg --title \"LordMouse $version\" --notes-file NOTES.md"
echo "Replacing a file that's already published? Save its download count first, because GitHub starts the new file at 0:"
echo "  gh workflow run uptime.yml"
