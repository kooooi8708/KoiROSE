# KoiRemark 用户备注

按账号和 UID 保存备注。可从用户菜单、消息操作或资料卡设置、修改和删除备注。支持三种昵称显示方式，资料卡保留原昵称。具体显示位置取决于宿主是否调用 `look.user`。界面跟随宿主切换简体中文、繁体中文和英语。

在设置中打开「用户备注」，或通过命令面板打开「管理用户备注」，即可搜索、批量导入导出和恢复备份。与 [user_notes](../user_notes/) 的备注与笔记示例相比，本例增加了集中管理、JSON 交换和 iiroseForge 迁移。两者都使用 `ui.decorate`，建议只启用一个以免昵称冲突。

## 安装与迁移

从 [1.2.1 发布页](https://github.com/kooooi8708/KoiROSE-Media-Station/releases/tag/koi.remark-v1.2.1) 下载安装包。已有 `koi.remark` 请直接更新，保留原账号数据。支持 Windows 和 Android，要求扩展 API `^1.2.0`。

「从旧版导入」默认保留已有备注。在线拉取需要旧端同时登录，确认后会通过蔷薇服务器向自己发送请求，旧端可能回复完整漫游配置。若只想在本机处理，请使用离线 JSON。详见[迁移与恢复](MIGRATION.md)。

## 构建与测试

在项目根目录使用 Flutter 3.50.2 和 Dart 3.14.2 执行以下命令。

```sh
flutter pub get
cd examples/extensions/user_remarks
flutter pub get
dart analyze
flutter test
cd ../../..
dart run tool/rosex.dart build examples/extensions/user_remarks -o koi.remark-1.2.1.rosex
```
