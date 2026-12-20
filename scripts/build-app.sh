#!/bin/zsh
# Builds build/LordMouse.app. Signs with your Developer ID if you have one, otherwise ad hoc.
set -euo pipefail
cd "${0:a:h}/.."
# App Intents (Siri, Shortcuts, Spotlight) need constant values from the compiler, then Apple's metadata tool.
work="$(mktemp -d)"
print -r -- '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider"]' > "$work/protocols.json"
# One app for Apple silicon and Intel Macs, macOS 14 and later.
arch=(--arch arm64 --arch x86_64)
# TESTCOPY=1 makes one to try beside the real LordMouse: it keeps its own data and keys, and never sends usage numbers.
if [[ -n "${TESTCOPY:-}" ]]; then arch+=(-Xswiftc -DTESTCOPY); fi
swift build -c release "${arch[@]}" --product LordMouse -Xswiftc -emit-const-values -Xswiftc -Xfrontend -Xswiftc -const-gather-protocols-file -Xswiftc -Xfrontend -Xswiftc "$work/protocols.json"
swift build -c release "${arch[@]}" --product lordmouse-mcp
app=build/LordMouse.app
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
bin="$(swift build -c release "${arch[@]}" --show-bin-path)"
cp "$bin/LordMouse" "$bin/lordmouse-mcp" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
# Where the compiler leaves them depends on the Xcode version: .build/out/…/LordMouse-p.build or .build/apple/…/LordMouse.build.
find "$PWD/.build" \( -path "*/Release/LordMouse-p.build/Objects-normal/arm64/*" -o -path "*/Release/LordMouse.build/Objects-normal/arm64/*" \) -name "*.swiftconstvalues" > "$work/consts.txt"
[[ -s "$work/consts.txt" ]] || { echo "The compiler's App Intents values are missing"; exit 1; }
print -rl -- "$PWD"/Sources/LordMouse/*.swift > "$work/sources.txt"
xcrun appintentsmetadataprocessor --output "$app/Contents/Resources" --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
  --module-name LordMouse --sdk-root "$(xcrun --sdk macosx --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build version/ {print $3}')" \
  --platform-family macOS --deployment-target 14.0 --target-triple arm64-apple-macos14.0 \
  --source-file-list "$work/sources.txt" --swift-const-vals-list "$work/consts.txt" --force 2>/dev/null
[[ -f "$app/Contents/Resources/Metadata.appintents/extract.actionsdata" ]] || { echo "App Intents metadata is missing"; exit 1; }
# Translations: the String Catalogs become a .lproj folder for each language.
scripts/strings.sh "$app/Contents/Resources"
xcrun actool Resources/LordMouse.icon --compile "$app/Contents/Resources" --app-icon LordMouse --platform macosx --minimum-deployment-target 14.0 --output-partial-info-plist "$(mktemp)" --errors --warnings --output-format human-readable-text >/dev/null
id="${SIGN_ID:-$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')}"
# The Claude Code helper first, then the app around it.
codesign --force --options runtime ${id:+--timestamp} --identifier app.lordmouse.mcp --sign "${id:--}" "$app/Contents/MacOS/lordmouse-mcp"
codesign --force --options runtime ${id:+--timestamp} --entitlements Resources/LordMouse.entitlements --sign "${id:--}" "$app"
codesign --verify --strict "$app" && echo "Built $app ($(du -sh "$app" | cut -f1 | tr -d ' '))"
