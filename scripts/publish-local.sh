#!/bin/zsh
# Publish without exporting the Sparkle key or granting GitHub CLI access.
set -euo pipefail
cd "${0:A:h:h}"
version="${1:?用法: ./scripts/publish-local.sh 0.13.4}"
python3 -c 'import sys; sys.path.insert(0,"scripts"); from release import version; version(sys.argv[1])' "$version"
tag="v$version"
stage="refs/heads/opennotes-signed/$tag"
remote="$(git remote get-url --push origin)"
case "$remote" in
    git@github.com:flyingc2004/opennotes.git|https://github.com/flyingc2004/opennotes.git) ;;
    *) echo '请确认 origin 指向 flyingc2004/opennotes' >&2; exit 1;;
esac
commit="$(git rev-parse HEAD)"
[[ "$(git branch --show-current)" == main && -z "$(git status --porcelain)" ]] || {
    echo '请先把改动提交到 main。' >&2; exit 1
}
git fetch --quiet "$remote" main
[[ "$(git rev-parse FETCH_HEAD)" == "$commit" ]] || { echo '请先同步远端 main。' >&2; exit 1; }
existing="$(git ls-remote "$remote" "refs/tags/$tag" "$stage")"
[[ -z "$existing" ]] || { echo '版本或暂存分支已存在，不能覆盖。' >&2; exit 1; }
if [[ "${2:-}" == --signed ]]; then
    # Reuse a locally tested, signed pair after a transport interruption.
    python3 scripts/release.py verify "$version"
else
    VERSION="$version" ./build-zh.sh
    swift run -j 5 -c debug ReminderChecks
    python3 scripts/release.py package "$version"
fi
# Only the two signed assets and source revision are in this temporary,
# parentless commit. No private key or working tree is added to it.
archive="OpenNotes-$version.zip"
zip_oid="$(git hash-object -w "build/release/$archive")"
xml_oid="$(git hash-object -w build/release/appcast.xml)"
src_oid="$(echo "$commit" | git hash-object -w --stdin)"
tree="$(printf '100644 blob %s\t%s\n' "$zip_oid" "$archive" "$xml_oid" appcast.xml "$src_oid" SOURCE | git mktree)"
bundle="$(git -c user.name=flyingc2004 -c user.email=186129775+flyingc2004@users.noreply.github.com commit-tree "$tree" -m "OpenNotes $tag 已签名发布文件")"
git push --atomic origin "${bundle}:${stage}" "${commit}:refs/tags/${tag}"
echo "已送交 GitHub Actions 验证并发布 $tag"
echo 'https://github.com/flyingc2004/opennotes/actions/workflows/release.yml'
