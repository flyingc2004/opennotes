#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p .sparkle
cd .sparkle
version=2.11.1
file="Sparkle-$version.tar.xz"
sha=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
verified() {
    [[ -f "$file" ]] && print -r -- "$sha  $file" | /usr/bin/shasum -a 256 -c - >/dev/null
}
if ! verified; then
    curl_args=(-fsSL --proto '=https' --retry 2 --connect-timeout 15 --max-time 300 -o "$file")
    /usr/bin/curl "${curl_args[@]}" "https://github.com/sparkle-project/Sparkle/releases/download/$version/$file" ||
        /usr/bin/curl "${curl_args[@]}" -H 'Accept: application/octet-stream' \
        'https://api.github.com/repos/sparkle-project/Sparkle/releases/assets/919603423'
fi
verified || { echo 'Sparkle 校验失败，请核对官方发布包。' >&2; exit 1; }
/usr/bin/tar -xf "$file" ./Sparkle.framework ./bin ./LICENSE
/usr/bin/codesign --verify --strict --deep Sparkle.framework
/usr/bin/codesign --verify --strict bin/generate_appcast
