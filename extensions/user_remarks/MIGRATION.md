# KoiRemark 1.2.0 旧版备注迁移

KoiRemark 1.2.0 沿用 koi.remark。1.0.1 用户请先导出备份，直接更新，不要卸载。按账号读取原备注和显示模式，首次改写已有数据前保存快照。支持昵称备注、菜单编辑、资料卡原昵称和三种显示模式。

使用 community.user-remarks 的 Beta 用户请先导出 JSON，停用 Beta，在正式版对应账号下选择「导入」。确认数据完整后再移除 Beta。

新增消息读取、发送和房间读取权限。可选的「从旧版导入」仅在确认后向自己发送请求，在线 iiroseForge 会通过蔷薇服务器返回完整漫游配置。也可使用离线 JSON。支持 Windows 和 Android，要求宿主扩展 API ^1.2.0。

## 同设备在线拉取（测试功能）

1. 先导出当前备注。让官方蔷薇花园客户端的 iiroseForge 保持在线，KoiROSE 登录同一账号。Android 可以用分屏减少后台暂停。若多个旧端同时在线，只保留希望迁移的旧端在线，插件使用首个匹配的有效回复。
2. 在 KoiROSE 更新此扩展。新增 message.read 和 message.send 权限，宿主授权范围包括公屏及私聊读取和代发消息。此功能仅查询自己与自己的会话，向自己发一条请求。不申请原始协议权限。
3. 在备注管理选择「从旧版导入」→「自动拉取旧版备注」。确认发送后，旧端会通过蔷薇服务器回复完整漫游配置，可能含其他设置并留下消息记录。若不接受请取消，改用离线 JSON。关闭窗口无法撤回已发请求。
4. 等待约 35 秒。插件每秒检查自己的最近 100 条私信，匹配 UID 和随机请求编号。收到回复后只转换 userRemark，显示计数，再次确认才合并。不会覆盖同 UID 备注。此操作是一次性迁移，不持续同步。
5. 若超时，可查看旧端有无「其他设备正在拉取本机配置」提示。有提示说明请求到达旧端，仍需确认回复是否进入 KoiROSE 自己的私信记录。若分片缺失、配置过大或客户端过滤消息，改用 JSON。反馈时只需提供提示文字、分片数和客户端版本，请勿分享原始私信。

当前只通过模拟宿主和字节码测试。真实服务器转发、旧端响应和宿主 recentPrivate 可见性尚未验证。旧版 JSOBin 解析限普通配置数据，不执行任何插件脚本。

## 如何取得旧版备注

1. 若已有 iiroseForge 本地服务的 `roamingConfig.json` 或只含 `userRemark` 的 JSON，可直接使用。完整配置可能含其他敏感设置，建议先通过附件中的离线 HTML 选文件并提取备注。
2. 若只有原浏览器里的数据，Windows 可在保存旧配置的浏览器配置文件中打开原站点，进入开发者工具的 Application / Storage → Local Storage → https://iirose.com，查看 `iiroseForge`，将其值保存为本地 UTF-8 JSON。不要分享完整配置。
3. 另一种方式是在原站点检查并手动执行源码包内的 `offline/export-remarks.js`（开发者工具 Snippets）。它只读取这一键，确认后下载仅含备注的 `iiroseForge-remarks.json`。不加载远程脚本，也不需要旧插件运行。请在可信页面操作。Android 如有已授权的浏览器远程调试环境，可在原标签页执行相同操作。没有原浏览器访问权或备份时，扩展无法提取隔离数据。
4. 用浏览器本地打开 `KoiRemark.html`，选文件或粘贴内容，点击「转换备注」。默认复制结果用于源码版。只有使用 `koi.remark` 1.0.1 时才勾选平铺输出，先在该插件「复制导出 JSON」另存备份，再「导入 JSON」并选「保留现有备注」。工具使用源码版 128 码元上限，请检查跳过数量。完成后清空工具、剪贴板和不需要的本地副本。

## 在源码版中导入和恢复

打开「备注管理 → 从旧版导入」。扩展只读检查自己私有目录根下名为 `roamingConfig.json` 的副本。只有此前确实放入该私有目录的副本才能被自动发现。检测不到时，粘贴离线工具默认输出或下列格式的 JSON，点「预览导入」。

```json
{"userRemark":{"001":"同学","1":"同事"}}
```

确认新增、重复和异常条数后再导入。UID 按字符串精确匹配，区分大小写和前导零，已有备注保留。备注为空、包含控制符或超过 200 个 UTF-16 码元的行跳过。重复 JSON 键和合并后超过 1000 条的批次整体拒绝。旧数据没有原昵称，初始保存为空。输入上限为 200 万个 UTF-16 码元。

每次旧版迁移和普通 JSON 合并前自动写入一份本机快照并回读校验。备份失败则停止。原有「导入」仍接受本插件导出的版本 1 JSON，同 UID 按原逻辑覆盖，请勿和「从旧版导入」混用。「恢复备份」会在确认后替换整本备注，包括导入后新做的修改。只保留最近一次导入前快照，后续导入会更新它。普通编辑不会更新此快照。宿主未提供跨键原子事务，主写入失败时备份可能已更新。

## 存储和权限核查

- [旧版加载器](https://qwq0.github.io/iiroseForge/l.js) 指向 [主程序](https://qwq0.github.io/iiroseForge/iiroseForge.js)。静态检查发现 `localStorage.getItem("iiroseForge")`、`localStorage.setItem("iiroseForge", ...)`、`je.roaming.userRemark[e.uid]`，以及本地服务读取 `roamingConfig.json`。备注位于 JSON 根字段 `userRemark`，键是被备注者 UID，值是字符串。没有按当前登录者 UID 嵌套的结构。`iiroseForgeLocal` 保存本地开关。主程序 SHA-256 为 `5e08ff380d3019e364ecf579cc872d063dd42656a1123e91e679d26aead10c60`。
- [当前附带的 SDK 1.3.0](../../packages/rose_ext/lib/src/rose_host.dart) 和 [官方 SDK 1.3.0](https://github.com/KoiROSE-Open-Source/KoiROSE/tree/cba800df0b362d01d4e61881945d006e94ddcddf/packages/rose_ext) 均未对插件提供浏览器站点存储入口。Windows 扩展不能任意读取浏览器配置目录，Android 还受应用沙箱隔离。新版的 Hooks.pickFile 是宿主服务拦截点。文件选择由独立离线工具完成。宿主私有目录与浏览器、下载目录、Forge 本地服务的目录不同。
- 本机按账号读写 book:UID。beforeUpgrade120:UID 保存首次改写前快照，beforeImport:UID 保存最近一次导入前快照。恢复操作将替换当前账号的备注和显示模式。
- 真实 Windows / Android 客户端侧载、实际登录和跨设备操作尚未实测。建议分别验证空数据、重复导入、重启持久化、恢复以及另一设备的 JSON 往返。

## 验证

使用 README 指定的 Flutter 3.50.2、Dart 3.14.2、锁定依赖和自带绑定表打包。原测试及新增测试共 16 项，使用模拟宿主。另可从完整源码压缩包项目根执行以下命令复核编译结果和离线工具。浏览器测试需要 Node.js、Playwright 和 /usr/bin/chromium，使用内存页面及模拟文件。

```sh
dart run tool/check_migration.dart extensions/user_remarks/build/koi.remark-1.2.0.rosex
cd offline
sh build.sh
node export-test.cjs
node browser.cjs
```
