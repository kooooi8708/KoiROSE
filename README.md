<p align="center">
  <img src="assets/icons/app_icon.png" width="96" height="96" alt="KoiROSE" />
</p>

<h1 align="center">KoiROSE</h1>

<p align="center">
  跨平台 IIROSE 客户端官方发行版（Windows / Android / macOS / iOS / Linux）与扩展开发套件（SDK 1.2.0、打包工具链、插件开发文档与示例模块）
</p>

<p align="center">
  <a href="https://github.com/KoiROSE-Open-Source/KoiROSE/releases/latest">下载客户端 (Windows / Android / macOS / iOS / Linux)</a> ·
  <a href="https://github.com/KoiROSE-Open-Source/KoiROSE/releases/tag/extensions-v1.2.0">官方扩展与示例包 (.rosex)</a> ·
  <a href="docs/README.md">插件开发文档</a> ·
  <a href="https://github.com/KoiROSE-Open-Source/KoiROSE-Media-Station">官方点歌台扩展</a>
</p>

---

## 仓库内容

本仓库用于发布 **KoiROSE** 客户端五端正式版安装包（见 [最新 Release](https://github.com/KoiROSE-Open-Source/KoiROSE/releases/latest)），并开源完整的插件开发生态（当前 SDK 接口版本 **`1.2.0`**）：

| 目录 | 说明 |
| --- | --- |
| [`docs/`](docs/README.md) | 插件开发文档（快速上手、清单与权限、SDK API 参考、**SDK 1.2 钩子与平台层指南**、打包与订阅源发布） |
| [`packages/rose_ext/`](packages/rose_ext/) | KoiROSE 公开扩展接口 SDK（`RosePlugin`、`RoseContext`、钩子 `Hooks` / `Tunables`、资源 `RoseAssets`、管线、插槽、权限与 UI 组件原语） |
| [`tool/rosex.dart`](tool/rosex.dart) | 扩展脚手架、`.rosex` 字节码打包与订阅源签名工具（`rosex` CLI） |
| [`examples/extensions/user_notes/`](examples/extensions/user_notes/) | SDK 1.2 示例：**用户备注**（`example.user_notes`），演示 `look.user` 别名、`menu.user` 菜单追加、`list.profileSections` 与 `ctx.invalidate` |
| [`examples/extensions/user_remarks/`](examples/extensions/user_remarks/) | **KoiRemark 用户备注**（`koi.remark`），与 `user_notes` 同样使用 `ui.decorate`，另提供备注管理、JSON 导入导出、iiroseForge 迁移与备份恢复 |
| [`examples/extensions/icon_theme/`](examples/extensions/icon_theme/) | SDK 1.2 示例：**图标主题**（`example.icon_theme`），演示 `assets/` 打包字体、`look.icon` 替换字形与 `look.theme` 种子色 |
| [`examples/extensions/device_fixes/`](examples/extensions/device_fixes/) | SDK 1.2 示例：**机型适配**（`example.device_fixes`），演示 `host.device`、可选钩子 `?`、`ctx.tune` 平台参数与 `service.nowPlaying` 拦截 |
| [`examples/extensions/keyword_highlight/`](examples/extensions/keyword_highlight/) | 示例模块：**关键词高亮**（`example.highlight`），演示声明式设置、事件管线、消息渲染、快捷键与事件监听 |
| [`extensions/translator/`](extensions/translator/) | 官方扩展：**翻译**（`imw.translator`），演示消息菜单动作、自定义设置页、`host.privacy` 隐私开关读取、网络请求与多语言包贡献 |
| [`extensions/quick_notes/`](extensions/quick_notes/) | 官方扩展：**快捷便签**（`imw.quick-notes`），演示输入框工具格与本地持久化 |
| [`extensions/protocol_terminal/`](extensions/protocol_terminal/) | 开发者扩展：**协议终端**（`devtools.protocol-terminal`），演示原始收发帧管线（`wire.in` / `wire.out`） |

> 官方点歌台扩展源码与独立发行版位于：[KoiROSE-Open-Source/KoiROSE-Media-Station](https://github.com/KoiROSE-Open-Source/KoiROSE-Media-Station)

## 安装扩展包（`.rosex`）

1. 前往官方扩展与示例独立发行版（[extensions-v1.2.0](https://github.com/KoiROSE-Open-Source/KoiROSE/releases/tag/extensions-v1.2.0)）下载所需 `.rosex` 文件（或自行编译）。
2. 打开 KoiROSE，进入左侧栏 **扩展 → 已安装**，点击右下角 **从文件安装** 浮窗按钮选择 `.rosex` 文件并确认权限即可完成侧载。

## 本地开发与打包扩展

前置条件：已安装 Flutter / Dart SDK（`sdk: ^3.14.0`）。

```bash
# 1. 拉取工具链依赖
flutter pub get

# 2. 创建新扩展模板
dart run tool/rosex.dart new extensions/my_plugin --id com.example.my-plugin --name "我的扩展" --author "你的名字"

# 3. 编译打包为 .rosex
dart run tool/rosex.dart build examples/extensions/user_notes -o example.user_notes-1.0.0.rosex
```

详细教程与 API 说明请参阅 [`docs/README.md`](docs/README.md)、[`docs/getting-started.md`](docs/getting-started.md) 与 [`docs/hooks-and-platform.md`](docs/hooks-and-platform.md)。
