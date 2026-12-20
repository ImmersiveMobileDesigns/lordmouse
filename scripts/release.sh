#!/bin/zsh
# Makes build/LordMouse-<version>-<build>.dmg for a GitHub release. Raise CFBundleVersion in Resources/Info.plist each time:
# LordMouse finds updates by the version, then by the build number in this file's name.
#
# Needs a Developer ID Application certificate. Pick one with SIGN_ID="Developer ID Application: …" if you have several.
# Notarizes when a notarytool profile is saved on this Mac. Save one once with:
#   xcrun notarytool store-credentials lordmouse --apple-id YOU@EXAMPLE.COM --team-id TEAMID
# (it asks for an app-specific password from account.apple.com). Use NOTARY_PROFILE to pick another name.
#
# Asks GitHub which build is out, so it needs GitHub's command line, signed in (gh auth login). It only reads there: it never publishes.
#
#   scripts/release.sh image [app]   Only makes build/LordMouse-test.dmg, to see how the disk image looks. Signs nothing and sends
#                                    nothing to Apple. Uses build/LordMouse.app unless you name another one.
#   scripts/release.sh layout        Arranges the disk image's window again in Finder and saves that in Resources/disk-image. Only needed
#                                    after changing the background or the places below, on a Mac where someone is logged in.
set -euo pipefail
unset TESTCOPY      # a release is never the copy for trying things
cd "${0:a:h}/.."
look=Resources/disk-image
repo=ImmersiveMobileDesigns/lordmouse      # where the releases are

# image <app> <dmg> [format]: the disk image people open, with LordMouse, an arrow and the Applications folder.
# How the window looks comes from a file Finder made earlier, so this works when nobody is at the screen.
image() {
  local stage; stage=$(mktemp -d)
  ditto "$1" "$stage/LordMouse.app"
  ln -s /Applications "$stage/Applications"
  mkdir "$stage/.background"
  cp "$look/background.tiff" "$stage/.background/"
  cp "$look/DS_Store" "$stage/.DS_Store"
  # The name has to stay LordMouse: the window finds its background by it.
  hdiutil create -volname LordMouse -srcfolder "$stage" -fs HFS+ -format "${3:-UDZO}" -ov "$2" >/dev/null 2> >(grep -v deprecated >&2)
  rm -rf "$stage"
}

layout() {
  [[ ! -e /Volumes/LordMouse ]] || { echo "Eject the disk image called LordMouse first."; exit 1; }
  # Finder writes down where this image is, so it goes in a folder that says nothing about this Mac.
  local work=/private/tmp/lordmouse-layout; mkdir "$work"; mkdir "$work/LordMouse.app"
  [[ -e "$look/DS_Store" ]] || touch "$look/DS_Store"
  image "$work/LordMouse.app" "$work/LordMouse.dmg" UDRW
  hdiutil attach "$work/LordMouse.dmg" -noautoopen >/dev/null 2>&1
  rm -f /Volumes/LordMouse/.DS_Store
  # 640 by 400 points, plus 28 for the title bar. The arrow in the background is level with the icons.
  local whole=0 placed=1
  osascript <<'END' || placed=0
tell application "Finder" to tell disk "LordMouse"
	open
	set current view of container window to icon view
	set toolbar visible of container window to false
	set statusbar visible of container window to false
	set pathbar visible of container window to false
	set bounds of container window to {200, 160, 840, 588}
	set o to icon view options of container window
	set arrangement of o to not arranged
	set icon size of o to 128
	set text size of o to 13
	set background picture of o to file ".background:background.tiff"
	close container window
	open
	delay 1 -- places set while the window is still changing end up lower
	set position of item "LordMouse.app" of container window to {170, 190}
	set position of item "Applications" of container window to {470, 190}
	try -- Only Macs that show hidden files see it. Outside the window, Finder can select it and scroll LordMouse out of view.
		set position of item ".background" of container window to {320, 274}
	end try
	update without registering applications
	delay 1
	set p to position of item "LordMouse.app" of container window
	set q to position of item "Applications" of container window
	close container window
	if p is not {170, 190} or q is not {470, 190} then error "Finder put the icons somewhere else."
end tell
END
  # Finder writes it in parts, a little later.
  for _ in {1..100}; do
    (( placed )) || break
    if grep -qa backgroundImageAlias /Volumes/LordMouse/.DS_Store 2>/dev/null; then whole=1; break; fi
    sleep 0.1
  done
  (( whole )) && { sleep 0.5; cp /Volumes/LordMouse/.DS_Store "$look/DS_Store"; }
  hdiutil detach /Volumes/LordMouse >/dev/null 2>&1
  rm -rf "$work"
  (( whole )) || { echo "Finder didn't save the window, so nothing was changed. Try again."; exit 1; }
  echo "Saved $look/DS_Store"
}

case "${1:-}" in
  image) app="${2:-build/LordMouse.app}"
         [[ -d "$app" ]] || { echo "There is no $app. Run scripts/build-app.sh first."; exit 1; }
         mkdir -p build; image "$app" build/LordMouse-test.dmg
         echo "Made build/LordMouse-test.dmg. It's only for looking at: don't publish it."; exit ;;
  layout) layout; exit ;;
  "") ;;
  *) echo "Use scripts/release.sh, scripts/release.sh image or scripts/release.sh layout."; exit 1 ;;
esac

version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
build=$(plutil -extract CFBundleVersion raw Resources/Info.plist)
# The same version again needs a higher build number, or nobody who has it is offered the update.
# Run this before you move the version's tag to the new commit.
unknown() {
  echo "STOPPED, nothing was built: $1"
  echo "Without the published build number, this could make a second build $build that nobody is offered. Check that you're online and that \"gh auth status\" says you're signed in, then run this again."
  exit 1
}
if ! last=$(git show "v$version:Resources/Info.plist" 2>/dev/null | plutil -extract CFBundleVersion raw - 2>/dev/null); then
  # Not every checkout has the tags, so ask the public repo. A version that was never out has no tag there either, and any build will do.
  tags=$(gh api "repos/$repo/git/matching-refs/tags/v$version" --jq '.[].ref') || unknown "GitHub didn't say whether v$version is already out."
  last=
  if print -r -- "$tags" | grep -qxF "refs/tags/v$version"; then
    last=$(gh api "repos/$repo/contents/Resources/Info.plist?ref=v$version" -H "Accept: application/vnd.github.raw" | plutil -extract CFBundleVersion raw -) \
      || unknown "v$version is out, but its build number couldn't be read from GitHub."
  fi
fi
[[ -z "$last" || "$last" == <-> ]] || unknown "the build number of v$version reads \"$last\", which isn't a number."
if [[ -n "$last" ]] && (( build <= last )); then
  echo "v$version is already out with build $last, and this is build $build. Raise CFBundleVersion in Resources/Info.plist first."; exit 1
fi

id="${SIGN_ID:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')}"
[[ -n "$id" ]] || { echo "No Developer ID Application certificate found. Release builds must be signed with one."; exit 1; }
SIGN_ID="$id" ./scripts/build-app.sh

app=build/LordMouse.app
dmg=build/LordMouse-$version-$build.dmg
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
image "$app" "$dmg"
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
new() { echo "  gh release create v$version -R $repo \"$dmg\" build/LordMouse.dmg --title \"LordMouse $version\" --notes-file build/NOTES.md"; }
again() {      # the names of the files that are there now
  echo "  gh workflow run uptime.yml -R $repo"
  echo "Wait until that is done: it saves the download count, and GitHub starts a replaced file at 0. Then:"
  echo "  gh release upload v$version \"$dmg\" build/LordMouse.dmg --clobber -R $repo"
  echo "  gh release edit v$version --notes-file build/NOTES.md -R $repo"
  local f
  for f; do
    # Copies before build 9 may take the first of these they find.
    [[ "$f" == LordMouse-*.dmg && "$f" != "${dmg:t}" ]] && echo "  gh release delete-asset v$version \"$f\" -R $repo"
  done
  echo "Then see that both new files have the checksum above. This downloads nothing, because every download is counted:"
  echo "  gh api repos/$repo/releases/tags/v$version --jq '.assets[] | .digest + \"  \" + .name'"
}
echo "Put the release notes in build/NOTES.md."
if there=$(gh api "repos/$repo/releases?per_page=100" --jq ".[] | select(.tag_name == \"v$version\") | .tag_name, .assets[].name"); then
  if [[ -n "$there" ]]; then
    echo "v$version is already on GitHub. Once its tag is on the new commit, replace its files. First:"; again "${(@f)there}"
  else
    echo "Publish with:"; new
  fi
else
  echo "GitHub didn't say whether v$version is already there. If it isn't:"; new
  echo "If it is, once its tag is on the new commit, first:"; again
  echo "and delete any older LordMouse-*.dmg from it."
fi
