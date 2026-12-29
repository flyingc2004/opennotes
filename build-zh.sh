#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache/clang" SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/cache/modules" SWIFT_MODULECACHE_PATH="$PWD/.build/cache/modules"
mkdir -p .build/cache
./scripts/prepare-sparkle.sh
swift_build_args=(--cache-path "$PWD/.build/cache" --config-path "$PWD/.build/config" --security-path "$PWD/.build/security"
         -j 5 -c release --arch arm64 --arch x86_64 --product StickyNotes)
/usr/bin/swift build "${swift_build_args[@]}"
products="$(/usr/bin/swift build "${swift_build_args[@]}" --show-bin-path)"
app="$PWD/build/便签中文版.app"
if [[ -e "$app" ]]; then
    /bin/mv "$app" "$app.old.$(/usr/bin/uuidgen)"
fi
r="$app/Contents/Resources"
/bin/mkdir -p "$app/Contents/MacOS" "$r/Licenses" "$r/zh-Hans.lproj"
/bin/cp Resources/Info.plist "$app/Contents/"
if [[ -n "${VERSION:-}" ]]; then
    [[ "$VERSION" =~ '^(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]?)\.(0|[1-9][0-9]?)$' ]] || { echo '版本号不正确' >&2; exit 1; }
    /usr/bin/plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
    /usr/bin/plutil -replace CFBundleVersion -string "$((287 + ${VERSION%%.*})).${VERSION#*.}" "$app/Contents/Info.plist"
fi
/bin/mkdir -p "$app/Contents/Frameworks"
/usr/bin/ditto .sparkle/Sparkle.framework "$app/Contents/Frameworks/Sparkle.framework"
/bin/cp .sparkle/LICENSE "$r/Licenses/Sparkle.txt"
# Remove debug symbols and local source paths before signing the two slices.
/usr/bin/strip -S -x "$products/StickyNotes" -o "$app/Contents/MacOS/StickyNotes"
/bin/cp Resources/ScheduleCN.icns "$r/"
/usr/bin/ditto "$products/KeyboardShortcuts_KeyboardShortcuts.bundle" "$r/KeyboardShortcuts_KeyboardShortcuts.bundle"
printf '"CFBundleDisplayName" = "便签中文版";\n"CFBundleName" = "便签中文版";\n' > "$r/zh-Hans.lproj/InfoPlist.strings"
/bin/cp LICENSE "$r/Licenses/StickyNotes.txt"
/bin/cp Vendor/KeyboardShortcuts/license "$r/Licenses/KeyboardShortcuts.txt"
/bin/cp Vendor/swift-cmark/COPYING "$r/Licenses/cmark.txt"
/bin/cp Vendor/swift-markdown/{LICENSE.txt,NOTICE.txt} "$r/Licenses/"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/codesign -s - --identifier local.stickynotescn.desktop --timestamp=none "$app"
/usr/bin/codesign --verify --strict --deep --verbose=1 "$app"
"$app/Contents/MacOS/StickyNotes" --check-resources
