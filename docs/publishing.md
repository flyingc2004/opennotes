# 发布 OpenNotes 更新

应用只订阅 [flyingc2004/opennotes 的稳定版清单](https://github.com/flyingc2004/opennotes/releases/latest/download/appcast.xml)。普通的代码提交不会推送给用户。稳定版标签使用 `v主版本.次版本.修订号`，例如 `v0.13.4`。次版本和修订号各最多两位数字。构建号在主版本上加 287，以便后续版本始终高于早期中文版的构建号 286。

## 本机签名后发布

私钥由维护者的 Mac 保管。普通使用者不需要 GitHub 账号、私钥或任何钥匙串授权。

1. 在 `docs/releases/版本号.txt` 中写本次更新说明，将改动提交并推送到 `main`。发布脚本会检查当前分支和远程地址。
2. 在持有更新签名密钥的 Mac 上运行 `./scripts/publish-local.sh 0.13.4`，将示例版本号换成新的稳定版本。
3. 脚本编译通用应用、运行测试，再由 Sparkle 的 `generate_appcast` 使用登录钥匙串中账号为 `flyingc2004.opennotes` 的专用签名密钥。请核对系统提示中的工具和密钥名称。验证已签名的文件只用公钥。
4. 脚本同时推送版本标签和临时分支 `opennotes-signed/v版本号`。临时分支只包含本次公开的 ZIP、更新清单及对应的源码提交号，不进入主分支历史。不要放入其他文件。
5. 在 [GitHub Actions](https://github.com/flyingc2004/opennotes/actions/workflows/release.yml) 查看发布结果。工作流核对标签、版本、应用标识、架构和两个签名，再创建 Release。成功后清理本次临时分支。

如果上传中断，请先检查标签和 Release 是否已存在。若两者与临时分支都不存在，且源码及签名文件没有变化，可加 `--signed` 参数复用已验证的本机安装包。若标签和临时分支都已创建但工作流因网络中断失败，可重跑对应任务。不要覆盖已发布的版本。每条稳定版 Release 都应同时含有 `OpenNotes-版本号.zip` 和 `appcast.xml`，否则客户端将无法检查最新版本。

## 可选的 GitHub Actions 签名

仅当维护者决定将密钥交给 GitHub Actions 后，才使用仓库加密 Secret `SPARKLE_PRIVATE_KEY`。它必须与应用内公钥配对。配置完成后，在 `main` 上创建并推送新版本标签即可让 Actions 构建、签名和发布。未配置 Secret 时，请用上面的本机发布命令，单独推送空标签不会发布未经签名的安装包。

任何可修改带密钥的工作流或创建发布标签的协作者都可能影响签名过程。采用云端签名时应限制发布权限、保护主分支和标签。不要把私钥写入仓库、工作流日志、命令行参数或聊天。

## 验证

构建完成后，运行 `python3 scripts/test-release.py`，用临时密钥和应用副本验证签名与篡改检测。真实发布文件可用 `python3 scripts/release.py verify 0.13.3 build/release` 校验，参数依次为版本号和下载目录。校验脚本及公钥应从可信的源代码副本获取。

运行 `"/Applications/便签中文版.app/Contents/MacOS/StickyNotes" --check-update-feed` 可以请求线上清单并检查 Sparkle 的验签结果，不会安装更新。若开发自己的衍生版本，请更换仓库地址、应用标识、更新密钥和发布账户。保管好用于既有客户端的原始密钥，遗失私钥后旧客户端不能自动信任新密钥。

更多细节见 [Sparkle 发布文档](https://sparkle-project.org/documentation/publishing/) 和 [GitHub Actions 密钥管理](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-secrets)。
