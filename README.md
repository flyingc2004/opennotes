<p align="center">
  <img src="docs/icon.png" width="100" height="100" alt="便签中文版图标">
</p>

# OpenNotes · 便签中文版

在 Mac 桌面上写 Markdown 便签，顺手安排提醒和日程。给待办加上 `@明天9点`，它就会出现在苹果「提醒事项」里。写上 `@明天15:00-16:00`，它就会成为「日历」里的一小时日程。

**v0.13.3** · macOS 14 及以上 · Swift / AppKit · [MIT 许可](LICENSE)

[下载稳定版](https://github.com/flyingc2004/opennotes/releases/latest) · [安装](#安装) · [写第一条待办](#写第一条待办) · [快捷键](#快捷键) · [详细使用说明](docs/guide.md)

## 主要功能

| 功能 | 可以做什么 |
| --- | --- |
| 桌面便签 | 将便签贴在桌面或保持置顶，双击顶栏折叠，按网格或层叠排列 |
| Markdown 编辑 | 直接编辑标题、粗体、链接、代码和列表，随时切换源码视图 |
| 待办清单 | 点击复选框切换完成状态，按回车延续列表，再按一次退出空白项 |
| 中文时间识别 | 支持今天、明天、后天、指定日期和跨午夜时段，钟点用阿拉伯数字，如 `@后天下午3点半` |
| 提醒事项与日历 | 单个时间创建提醒，时间段创建日程。也可以点击铃铛，在弹窗中选起止时间 |
| 查找与整理 | 全局搜索、从剪贴板新建、设置颜色、按 `#标签` 隐藏便签、归档和恢复 |
| 文件存储 | 以 Markdown 文件保存，可选择本机、iCloud 云盘或 Obsidian 仓库，支持 Obsidian 今日日记和模板 |
| 自动更新 | 每天检查 OpenNotes 稳定版，验证更新清单和安装包签名，确认后安装并重启 |

## 安装

在 [GitHub Releases](https://github.com/flyingc2004/opennotes/releases) 选择 `OpenNotes-版本号.zip`，解压后将 **便签中文版.app** 拖入「应用程序」。支持 Apple 芯片和 Intel Mac。点击菜单栏的日历时钟图标开始使用。

### 自动更新

- 从 **0.13.2 或更早版本**升级时需要手动替换一次应用。先退出旧版，保留便签数据目录。
- 从 **0.13.3** 起，应用运行时默认每天检查一次。点击菜单栏的「检查更新…」可随时手动检查，取消「每天自动检查更新」可关闭后台检查。普通代码提交不会触发客户端更新。
- 只检查 `flyingc2004/opennotes` 的稳定发布。应用已内置公钥，用户无需获取密钥、输入发布者密码或登录 GitHub。更新不会上传便签内容。安装前由用户确认。
- 此构建使用本地签名，未经 Apple Developer ID 签名及公证。首次安装时 macOS 可能阻止打开。应用内更新签名不能为首次下载的副本证明身份。请核对来源，参考 [Apple 的安全说明](https://support.apple.com/zh-cn/102445)。

### 从源码构建

准备一台运行 macOS 14 或更高版本的 Mac，并安装带 **Swift 6.2 或更高版本**的 Xcode 或 Command Line Tools。可用 `swift --version` 确认版本。首次构建时脚本会从 Sparkle 官方仓库下载固定版本的框架，并核对 SHA-256。其他依赖已随源码提供。

```zsh
git clone https://github.com/flyingc2004/opennotes.git
cd opennotes
./build-zh.sh
open build
```

将访达中生成的 **便签中文版.app** 拖到「应用程序」并打开。点击屏幕顶部菜单栏的日历时钟图标即可新建便签、查找内容或打开设置。

中文版与英文原版使用独立的数据目录，不会自动导入原版便签。日常使用无需编译。维护者请参阅[签名与发布指南](docs/publishing.md)。

## 写第一条待办

1. 按 **⌘⇧S** 新建便签，在正文输入「取快递」，按 **⌘↩** 把这一行变成待办。
2. 在末尾输入空格和 `@明天9点`，停顿约两秒。首次使用时按提示允许访问「提醒事项」。
3. 打开「提醒事项」的默认列表，找到「取快递」。回到便签勾选这一行，关联的提醒会被标记为已完成。

不想手写时间时，把光标放到那一行，按 **⌘⇧R** 或点击右下角的铃铛，选择「提醒事项」或「日历日程」。

| 便签正文 | 写入位置和时间 |
| --- | --- |
| `- [ ] 买咖啡豆` | 只保存在便签中 |
| `- [ ] 取快递 @15:30` | 提醒事项 · 下一次 15:30 |
| `- [ ] 交报告 @后天下午3点半` | 提醒事项 · 后天 15:30 |
| `- [ ] 项目讨论 @明天15:00-16:00` | 日历 · 明天 15:00 至 16:00 |
| `- [ ] 夜班交接 @23:30-次日00:15` | 日历 · 跨午夜的 45 分钟 |

每行只写一个时间或时间段。指定日期可用 `@2030-05-01 09:30`。相对日期在首次同步时确定，第二天勾选不会把任务推迟一天。若计划创建日程，建议一次填好起止时间，避免先生成单独的提醒。

> **注意**　把带时间的待办粘贴进普通便签可能会创建真实的系统记录。可以在「设置 → 通用」暂停定时同步，或单独关闭日历写入。

## 勾选后会发生什么

| 关联记录 | 勾选 | 取消勾选 |
| --- | --- | --- |
| 提醒事项 | 将系统提醒标为已完成 | 恢复为未完成 |
| 日历日程 | 标题变为「✓ 项目讨论」 | 移除应用添加的 ✓ |

日历日程没有原生的完成开关。标题上的 ✓ 保留原定时间和通知，也不会额外创建提醒。对于旧版漏同步的勾选，点菜单栏图标 → **重新同步已勾选项…**，核对数量后确认。它只更新仍能唯一匹配的已勾选项。

- **同步方向**　便签向系统单向写入。在系统应用里修改记录不会回写便签。Obsidian 的日记窗口不参与定时同步。
- **删除与改期**　同类任务改标题或时间会更新关联记录。删掉待办、归档便签或在提醒和日程间切换时，旧记录会保留。需要取消时，请在对应的系统应用中操作。
- **访问权限**　提醒事项和日历分别授权。若日程可以创建却无法更新，请在「系统设置 → 隐私与安全性 → 日历」确认已允许完全访问。只读、重复或带参与者的日程请在日历中手动编辑。

## 快捷键

| 范围 | 默认快捷键 | 操作 |
| --- | --- | --- |
| 全局 | ⌘⇧S | 新建便签 |
| 全局 | ⌘⇧F | 查找便签 |
| 全局 | ⌘⇧L | 打开所有便签 |
| 全局 | ⌘⇧H | 隐藏或显示所有便签 |
| 全局 | ⌘⌥⇧V | 从剪贴板新建便签 |
| 便签内 | ⌘↩ | 转成待办或切换完成状态 |
| 便签内 | ⌘⇧R | 设置提醒或日程 |
| 便签内 | ⌘K | 打开命令面板 |
| 便签内 | ⌘⌥F | 切换置顶 |
| 便签内 | ⌘⌥U | 切换 Markdown 源码 |
| 便签内 | ⌘W | 归档当前便签 |

## 数据与开发

点击菜单栏的「在访达中显示存储文件夹」可查看笔记。默认本机目录为 `~/Library/Application Support/StickyNotesCN/`。其中的 `reminder-links.json` 包含任务标题、时间和系统记录标识。备份时请保留此文件，提交代码时请勿上传个人数据。

在项目根目录运行 `swift run -c debug ReminderChecks` 可检查时间解析、待办勾选、记录关联和日期弹窗。测试使用临时便签、模拟写入和未保存的 EventKit 对象，不会创建真实提醒或日程。

| 源码 | 用途 |
| --- | --- |
| [UpdateService.swift](Sources/StickyNotesKit/UpdateService.swift) | 检查稳定版本，验证签名和下载来源 |
| [发布工作流](.github/workflows/release.yml) | 构建、验证并发布 GitHub Releases |
| [TimedTask.swift](Sources/StickyNotesKit/TimedTask.swift) | 解析时间、匹配已有任务、生成更新计划 |
| [ReminderPicker.swift](Sources/StickyNotesKit/ReminderPicker.swift) | 选择提醒时间和日程起止时间 |
| [ReminderSync.swift](Sources/StickyNotesKit/ReminderSync.swift) | 管理授权、保存关联、同步提醒和补同步勾选 |
| [CalendarWriter.swift](Sources/StickyNotesKit/CalendarWriter.swift) | 写入日程、管理标题上的完成标记 |
| [Checks/main.swift](Checks/main.swift) | 本地功能检查 |

## 来源与许可

OpenNotes 是 Ronica Yu 的 [Sticky Notes v0.13.0](https://github.com/ronicayu/sticky-notes/tree/v0.13.0) 的中文衍生版本，保留原项目的 [MIT 许可证](LICENSE)。本版本增加了简体中文界面、中文时间解析、苹果提醒事项与日历联动、完成状态同步和独立图标，使用本仓库自己的更新源。

自动更新使用 [Sparkle](https://github.com/sparkle-project/Sparkle)，其许可证随应用一同分发。仓库内附的依赖保留各自的许可和声明，包括 [KeyboardShortcuts](Vendor/KeyboardShortcuts/license)、[swift-markdown](Vendor/swift-markdown/LICENSE.txt)（[NOTICE](Vendor/swift-markdown/NOTICE.txt)）和 [swift-cmark](Vendor/swift-cmark/COPYING)。
