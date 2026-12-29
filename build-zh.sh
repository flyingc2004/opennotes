#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache/clang" SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/cache/modules" SWIFT_MODULECACHE_PATH="$PWD/.build/cache/modules"
mkdir -p .build/cache
/usr/bin/swift build --cache-path "$PWD/.build/cache" --config-path "$PWD/.build/config" --security-path "$PWD/.build/security" -j 5 -c release --product StickyNotes
app="$PWD/build/便签中文版.app"
if [[ -e "$app" ]]; then
    /bin/mv "$app" "$app.old.$(/usr/bin/uuidgen)"
fi
r="$app/Contents/Resources"
/bin/mkdir -p "$app/Contents/MacOS" "$r/Licenses" "$r/zh-Hans.lproj"
/bin/cp Resources/Info.plist "$app/Contents/"
/bin/cp .build/release/StickyNotes "$app/Contents/MacOS/StickyNotes"
/bin/cp Resources/ScheduleCN.icns "$r/"
/usr/bin/ditto .build/release/KeyboardShortcuts_KeyboardShortcuts.bundle "$r/KeyboardShortcuts_KeyboardShortcuts.bundle"
printf '"CFBundleDisplayName" = "便签中文版";\n"CFBundleName" = "便签中文版";\n' > "$r/zh-Hans.lproj/InfoPlist.strings"
/bin/cp LICENSE "$r/Licenses/StickyNotes.txt"
/bin/cp Vendor/KeyboardShortcuts/license "$r/Licenses/KeyboardShortcuts.txt"
/bin/cp Vendor/swift-cmark/COPYING "$r/Licenses/cmark.txt"
/bin/cp Vendor/swift-markdown/{LICENSE.txt,NOTICE.txt} "$r/Licenses/"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/codesign -s - --identifier local.stickynotescn.desktop --timestamp=none "$app"
/usr/bin/codesign --verify --strict --deep --verbose=1 "$app"
"$app/Contents/MacOS/StickyNotes" --check-resources
