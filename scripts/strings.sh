#!/bin/zsh
# The app's translations live in String Catalogs: Resources/Localizable.xcstrings (the app's own windows, menu and alerts,
# and what LordMouse says about each step, from Said("…") in Sources/LordMouseCore)
# and Resources/InfoPlist.xcstrings (the macOS permission prompts).
#
#   scripts/strings.sh [folder]   Compiles the catalogs into a <language>.lproj folder for each language, in folder
#                                 (build/LordMouse.app/Contents/Resources by default). build-app.sh does this.
#                                 For a debug build: scripts/strings.sh .build/debug, then
#                                 .build/debug/LordMouse -AppleLanguages "(de)"
#   scripts/strings.sh sync       After changing the app's text: asks the compiler for every string the app shows
#                                 and adds new ones to Localizable.xcstrings. Strings no longer used are marked stale.
#   scripts/strings.sh check      Lists strings that are missing a translation.
set -euo pipefail
cd "${0:a:h}/.."
catalog=Resources/Localizable.xcstrings
languages=(de es fr hi it ja ko nl pt-BR zh-Hans)

case "${1:-}" in
sync)
  work="$(mktemp -d)"
  swift build --scratch-path "$work/build" --product LordMouse -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$work/strings" >/dev/null
  # The app's own files and LordMouseCore's messages. Siri and Shortcuts phrases (Intents.swift) need an AppShortcuts catalog of their own.
  files=("$work"/strings/*.stringsdata(N))
  files=(${files:#*/Intents.stringsdata})
  files=(${(f)"$(for f in $files; do grep -qE '/Sources/LordMouse(Core)?/' "$f" && print -r -- "$f"; done)"})
  xcrun xcstringstool sync "$catalog" --stringsdata "${files[@]}"
  rm -rf "$work"
  echo "Synced $catalog. Translate what scripts/strings.sh check lists."
  ;;
check)
  python3 - "$catalog" "${languages[@]}" <<'EOF'
import json, sys
catalog, languages = sys.argv[1], sys.argv[2:]
strings = json.load(open(catalog))["strings"]
missing = []
for key, s in strings.items():
    if s.get("shouldTranslate") is False or s.get("extractionState") == "stale":
        continue
    have = s.get("localizations", {})
    gaps = [l for l in languages if l not in have]
    if gaps:
        missing.append(f"{key!r}: {', '.join(gaps)}")
print("\n".join(missing) if missing else f"Every string is translated into {len(languages)} languages.")
sys.exit(1 if missing else 0)
EOF
  ;;
*)
  out="${1:-build/LordMouse.app/Contents/Resources}"
  mkdir -p "$out"
  for c in Resources/*.xcstrings; do xcrun xcstringstool compile "$c" --output-directory "$out"; done
  ;;
esac
