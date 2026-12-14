// The published rosex bindings export this Material library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:rose_ext/rose_ext.dart';
import 'package:rose_ext/ui.dart';

import 'remarks.dart';
import 'forge_adapter.dart';
import 'forge_wire.dart';
import 'store.dart';

Widget guardedRemarkView(RemarksStore store, Widget child) {
  return ListenableBuilder(
    listenable: store,
    child: child,
    builder: (BuildContext context, Widget? content) {
      if (store.active) return content!;
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('请登录后重新打开，或检查账号和扩展状态。'),
      );
    },
  );
}

Future<void> showRemarkEditor(
  BuildContext context,
  RoseHost host,
  RemarksStore store,
  String uid,
  String fallbackName,
) async {
  if (!store.active) return;
  final previous = store.find(uid);
  final liveName = host.user.byUid(uid)?.name ?? '';
  final originalName = liveName.isEmpty ? fallbackName : liveName;
  var dialogOpen = true;
  try {
    await host.ui.showModal<void>(
      context,
      title: '设置备注',
      maxDialogWidth: 440,
      builder: (BuildContext modalContext) => guardedRemarkView(
        store,
        _RemarkEditor(
          store: store,
          uid: uid,
          originalName: originalName,
          previous: previous,
          isOpen: () => dialogOpen,
        ),
      ),
    );
  } finally {
    dialogOpen = false;
  }
}

class RemarksPanel extends StatefulWidget {
  const RemarksPanel({
    super.key,
    required this.host,
    required this.store,
    required this.roomUpdates,
  });

  final RoseHost host;
  final RemarksStore store;
  final Listenable roomUpdates;

  @override
  State<RemarksPanel> createState() => _RemarksPanelState();
}

class _RemarksPanelState extends State<RemarksPanel> {
  final TextEditingController _search = TextEditingController();
  bool _showRoom = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _selectRoom(bool showRoom) {
    setState(() {
      _showRoom = showRoom;
    });
  }

  void _refresh() {
    setState(() {});
  }

  Future<void> _restore([bool original = false]) async {
    final store = widget.store;
    final ui = widget.host.ui;
    try {
      final saved = store.backupJson(original);
      if (saved == null) {
        ui.toast('当前账号暂无此备份。');
        return;
      }
      final count = readBook(saved).rows.length;
      final before = store.exportJson();
      final confirmed = await ui.confirm(
        context,
        title: original ? '恢复首次改写前快照' : '恢复导入前备份',
        message:
            '将当前 ${store.entries.length} 条备注替换为备份中的 $count 条。后续编辑会丢失，建议先导出。',
        confirmLabel: '恢复',
        destructive: true,
      );
      if (!mounted || !store.active || !confirmed) return;
      final error = await store.restore(saved, before, original);
      if (mounted && store.active) ui.toast(error ?? '已恢复导入前备份。');
    } catch (_) {
      if (mounted && store.active) ui.toast('备份无法读取或格式损坏，未恢复。');
    }
  }

  Future<void> _transfer(bool exporting, {bool legacy = false}) async {
    final store = widget.store;
    if (!store.active) return;
    await widget.host.ui.showModal<void>(
      context,
      title: legacy
          ? '从旧版导入'
          : exporting
          ? '导出备注'
          : '导入备注',
      builder: (BuildContext modalContext) => guardedRemarkView(
        store,
        _RemarkTransfer(
          host: widget.host,
          store: store,
          exporting: exporting,
          legacy: legacy,
        ),
      ),
    );
  }

  List<UserRemark> _rows() {
    final store = widget.store;
    final members = <String, String>{};
    for (final user in widget.host.room.members) {
      if (validUid(user.uid)) members[user.uid] = user.name;
    }

    final query = _search.text.trim().toLowerCase();
    final rows = <UserRemark>[];
    final Iterable<String> uids = _showRoom
        ? members.keys
        : store.entries.map((UserRemark item) => item.uid);
    for (final uid in uids) {
      final saved = store.find(uid);
      final name = members[uid] ?? saved?.originalName ?? '';
      final remark = saved?.remark ?? '';
      if (uid.toLowerCase().contains(query) ||
          name.toLowerCase().contains(query) ||
          remark.toLowerCase().contains(query)) {
        rows.add(UserRemark(uid, remark, name));
      }
    }
    rows.sort((UserRemark a, UserRemark b) {
      final result = _displayName(a)
          .toLowerCase()
          .compareTo(_displayName(b).toLowerCase());
      return result == 0 ? a.uid.compareTo(b.uid) : result;
    });
    return rows;
  }

  String _displayName(UserRemark row) {
    if (row.remark.isNotEmpty) return row.remark;
    return row.originalName.isEmpty ? row.uid : row.originalName;
  }

  Widget _results() {
    return ListenableBuilder(
      listenable: widget.roomUpdates,
      builder: (BuildContext context, Widget? child) {
        if (!widget.store.active) return const SizedBox.shrink();
        final rows = _rows();
        if (rows.isEmpty) {
          return ListView(
            children: <Widget>[
              RoseEmptyState(
                icon: RoseIcons.search,
                title: _search.text.trim().isNotEmpty
                    ? '找不到匹配的用户'
                    : (_showRoom ? '当前房间没有可显示的成员' : '还没有用户备注'),
              ),
            ],
          );
        }
        return ListView.builder(
          itemCount: rows.length,
          itemBuilder: (BuildContext context, int index) {
            final row = rows[index];
            final original = row.originalName.isEmpty ? '未知' : row.originalName;
            return ListTile(
              leading: const Icon(RoseIcons.person),
              title: Text(
                _displayName(row),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                row.remark.isEmpty
                    ? 'UID  ${row.uid}'
                    : '原昵称  $original\nUID  ${row.uid}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(RoseIcons.edit),
              onTap: () => showRemarkEditor(
                context,
                widget.host,
                widget.store,
                row.uid,
                row.originalName,
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return ListenableBuilder(
      listenable: store,
      builder: (BuildContext context, Widget? child) {
        if (!store.active) return const SizedBox.shrink();
        if (store.loadFailed) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Text('本地备注读取失败，已暂停写入以保留原数据。'),
          );
        }
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final content = Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: <Widget>[
                      TextButton(
                        onPressed: () async {
                          final result = await store.nextMode();
                          if (result != null && mounted)
                            widget.host.ui.toast(result);
                        },
                        child: Text(['仅备注', '备注（原昵称）', '原昵称（备注）'][store.mode]),
                      ),
                      ChoiceChip(
                        label: const Text('已保存'),
                        selected: !_showRoom,
                        onSelected: (bool _) => _selectRoom(false),
                      ),
                      ChoiceChip(
                        label: const Text('当前房间'),
                        selected: _showRoom,
                        onSelected: (bool _) => _selectRoom(true),
                      ),
                      if (_showRoom)
                        IconButton(
                          tooltip: '刷新成员',
                          icon: const Icon(RoseIcons.refresh),
                          onPressed: _refresh,
                        ),
                      TextButton(
                        onPressed: () => _transfer(false, legacy: true),
                        child: const Text('从旧版导入'),
                      ),
                      TextButton(
                        onPressed: () => _restore(),
                        child: const Text('恢复备份'),
                      ),
                      TextButton(
                        onPressed: () => _restore(true),
                        child: const Text('恢复升级快照'),
                      ),
                      TextButton(
                        onPressed: () => _transfer(false),
                        child: const Text('导入'),
                      ),
                      TextButton(
                        onPressed: () => _transfer(true),
                        child: const Text('导出'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  RoseSearchField(
                    controller: _search,
                    hintText: '搜索备注、原昵称或 UID',
                    onChanged: (String _) => _refresh(),
                  ),
                  const SizedBox(height: 6),
                  Expanded(child: _results()),
                ],
              ),
            );
            if (constraints.hasBoundedHeight) return content;
            return SizedBox(height: 480, child: content);
          },
        );
      },
    );
  }
}

class _RemarkEditor extends StatefulWidget {
  const _RemarkEditor({
    required this.store,
    required this.uid,
    required this.originalName,
    required this.previous,
    required this.isOpen,
  });

  final RemarksStore store;
  final String uid;
  final String originalName;
  final UserRemark? previous;
  final bool Function() isOpen;

  @override
  State<_RemarkEditor> createState() => _RemarkEditorState();
}

class _RemarkEditorState extends State<_RemarkEditor> {
  final TextEditingController _text = TextEditingController();
  bool _working = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text.text = widget.previous?.remark ?? '';
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit(bool deleting) async {
    if (_working || !widget.store.active) return;
    final remark = _text.text.trim();
    if (!deleting && !validRemark(remark)) {
      setState(() {
        _error = '请输入一行非空备注，最多 200 个字符（部分表情计 2 个）。';
      });
      return;
    }
    setState(() {
      _working = true;
      _error = null;
    });

    final result = await widget.store.change(
      uid: widget.uid,
      remark: deleting ? '' : remark,
      originalName: widget.originalName,
      previous: widget.previous,
    );
    if (!mounted || !widget.isOpen() || !widget.store.active) return;
    if (result == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _working = false;
      _error = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.originalName.isEmpty ? '未知' : widget.originalName;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text('原昵称  $name'),
          Text('UID  ${widget.uid}'),
          const SizedBox(height: 12),
          const Text('本机备注'),
          TextField(
            controller: _text,
            autofocus: true,
            enabled: !_working,
            onSubmitted: (String _) => _submit(false),
          ),
          if (_error != null) _ErrorText(_error!),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: <Widget>[
              if (widget.previous != null)
                TextButton(
                  onPressed: _working ? null : () => _submit(true),
                  child: const Text('删除备注'),
                ),
              TextButton(
                onPressed: _working ? null : () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: _working ? null : () => _submit(false),
                child: const Text('保存'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RemarkTransfer extends StatefulWidget {
  const _RemarkTransfer({
    required this.host,
    required this.store,
    required this.exporting,
    required this.legacy,
  });

  final RoseHost host;
  final RemarksStore store;
  final bool exporting;
  final bool legacy;

  @override
  State<_RemarkTransfer> createState() => _RemarkTransferState();
}

class _RemarkTransferState extends State<_RemarkTransfer> {
  final TextEditingController _text = TextEditingController();
  bool _working = false;
  String? _status;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.exporting) _text.text = widget.store.exportJson();
    if (widget.legacy) {
      _working = true;
      _detect();
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _showStatus(String status, bool failed) {
    if (!mounted || !widget.store.active) return;
    setState(() {
      _working = false;
      _status = status;
      _failed = failed;
    });
  }

  Future<void> _detect() async {
    try {
      final source = await widget.store.readPrivateCopy();
      if (!mounted || !widget.store.active) return;
      if (source == null) {
        _showStatus('未找到 roamingConfig.json 副本。可直接选择在线拉取。', false);
        return;
      }
      final preview = ForgeAdapter.preview(source, widget.store.entries);
      // Keep unrelated Forge settings out of the editable text field.
      _privateSource = source;
      _showStatus('检测到配置副本，可导入 ${preview.additions.length} 条。', false);
    } on FormatException catch (e) {
      _showStatus('配置副本无法解析。 ${e.message}', true);
    } catch (_) {
      _showStatus('无法读取私有配置副本，请检查文件权限或粘贴 JSON。', true);
    }
  }

  String? _privateSource;

  Future<void> _online() async {
    if (_working || !widget.store.active) return;
    final host = widget.host;
    setState(() {
      _working = true;
      _status = null;
    });
    String failure = '无法读取当前账号，请检查登录和用户资料权限。';
    try {
      final uid = host.user.self?.uid ?? '';
      if (uid.isEmpty) {
        _showStatus(failure, true);
        return;
      }
      final ok = await host.ui.confirm(
        context,
        title: '向自己的账号发送拉取请求？',
        message: '请保持官方客户端和 iiroseForge 同账号在线。在线旧端将通过蔷薇服务器发回完整漫游配置，可能包含其他设置并留在私信记录中。本插件仅提取备注，预览后再确认写入。',
        confirmLabel: '发送请求',
      );
      if (!mounted || !widget.store.active) return;
      if (!ok) {
        _showStatus('已取消，未发送。', false);
        return;
      }
      failure = '无法读取自己的私信，请检查消息读取授权。';
      final seen = <String>{};
      for (final m in host.message.recentPrivate(uid, limit: 100)) {
        if (m.text.startsWith('iiroseForge:')) seen.add(m.text);
      }
      failure = '无法生成请求，请检查宿主版本。';
      String id = '';
      for (final b in host.crypto.randomBytes(16)) {
        id += b.toRadixString(16).padLeft(2, '0');
      }
      final box = Inbox(id);
      final request = configRequest(id);
      if (host.user.self?.uid != uid) {
        _showStatus('账号已变化，请重试。', true);
        return;
      }
      failure = '发送失败，请检查私信发送权限、连接及频率限制。';
      await host.message.sendPrivate(uid, request);
      failure = '读取回复失败，请检查消息读取权限。';
      for (int step = 0; step < 35; step++) {
        if (!mounted || !widget.store.active) return;
        if (host.user.self?.uid != uid) {
          _showStatus('账号已变化，已停止拉取。', true);
          return;
        }
        for (final m in host.message.recentPrivate(uid, limit: 100)) {
          if (m.senderUid != uid || (m.peerUid != null && m.peerUid != uid))
            continue;
          final text = m.text;
          if (!text.startsWith('iiroseForge:') ||
              text == request ||
              text.length > 8500 ||
              !seen.add(text))
            continue;
          final data = box.accept(text);
          if (data != null) {
            await _migrate(data, uid);
            return;
          }
        }
        setState(() {
          _status = '等待旧端回复（${35 - step} 秒） ${box.progress}';
          _failed = false;
        });
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      _showStatus(
        box.progress.isNotEmpty
            ? '${box.progress}，分片不完整，未导入。'
            : box.issue.isNotEmpty
            ? box.issue
            : '未收到匹配回复。请确认旧端未被后台暂停。宿主也可能过滤自发私信，请改用 JSON。',
        true,
      );
    } catch (_) {
      _showStatus(failure, true);
    }
  }

  Future<void> _migrate([String? online, String? owner]) async {
    final store = widget.store;
    try {
      final source =
          online ?? (_text.text.trim().isEmpty ? _privateSource : _text.text);
      if (source == null) {
        _showStatus('请先粘贴旧版 JSON。', true);
        return;
      }
      final before = store.exportJson();
      final preview = ForgeAdapter.preview(source, store.entries);
      final count = preview.additions.length;
      final stats =
          '新增 $count 条 · 保留重复 ${preview.existing} 条 · 跳过无效 ${preview.invalid} 条';
      if (count == 0) {
        _showStatus(stats, false);
        return;
      }
      if (store.entries.length + count > maxRemarks) {
        _showStatus('$stats。合并超过 1000 条，请精简文件。', true);
        return;
      }
      final ok = await widget.host.ui.confirm(
        context,
        title: '确认导入',
        message: '$stats。保留本机同 UID 备注，自动更新最近一次导入前备份。',
        confirmLabel: '确认导入',
      );
      if (!mounted || !store.active) return;
      if (!ok) {
        _showStatus('已取消，未修改备注。', false);
        return;
      }
      if (owner != null && widget.host.user.self?.uid != owner) {
        _showStatus('账号已变化，未导入。', true);
        return;
      }
      final error = await store.migrate(preview, before);
      if (error == null && mounted && store.active) {
        _text.clear();
        _privateSource = null;
      }
      _showStatus(error ?? '已导入 $count 条，可在备注管理中恢复备份。', error != null);
    } on FormatException catch (e) {
      _showStatus(e.message, true);
    } catch (_) {
      _showStatus('导入失败，请检查 JSON 与本机存储。', true);
    }
  }

  Future<void> _apply() async {
    if (_working || !widget.store.active) return;
    setState(() {
      _working = true;
      _status = null;
    });

    if (widget.legacy) {
      await _migrate();
      return;
    }
    if (widget.exporting) {
      try {
        await widget.host.ui.copyText(_text.text);
        _showStatus('JSON 已复制。', false);
      } catch (_) {
        _showStatus('复制失败，可选中文本手动复制。', true);
      }
      return;
    }

    Map<String, UserRemark> imported;
    try {
      imported = decodeRemarks(_text.text.trim());
    } catch (_) {
      _showStatus('无法导入。请检查 JSON 版本、字段、条数和重复的 UID。', true);
      return;
    }
    final store = widget.store;
    final before = store.exportJson();
    final conflicts = imported.keys
        .where((uid) => store.find(uid) != null)
        .length;
    if (conflicts > 0) {
      final overwrite = await widget.host.ui.confirm(
        context,
        title: '同一 UID 的备注如何处理？',
        message: '已有 $conflicts 条。确认将覆盖同 UID 备注，取消则不导入。',
        confirmLabel: '覆盖已有备注',
        destructive: true,
      );
      if (!mounted || !store.active) return;
      if (before != store.exportJson()) {
        _showStatus('备注已变化，请重试。', true);
        return;
      }
      if (!overwrite) {
        _showStatus('已取消，未导入。', false);
        return;
      }
    }
    final result = await widget.store.merge(imported);
    if (result != null) {
      _showStatus(result, true);
    } else {
      if (mounted && widget.store.active) _text.clear();
      _showStatus('已导入 ${imported.length} 条备注。', false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final exporting = widget.exporting;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (widget.legacy)
            FilledButton(
              onPressed: _working ? null : _online,
              child: const Text('自动拉取旧版备注'),
            ),
          if (widget.legacy) const SizedBox(height: 8),
          Text(
            widget.legacy
                ? '或手动导入 JSON。浏览器数据受系统隔离，无法直接读取。请粘贴含 userRemark 的配置。'
                : exporting
                ? 'JSON 包含 UID、备注和保存时的原昵称。'
                : '粘贴导出的 JSON。可导入 Beta 版导出的 JSON。遇到重复 UID 会询问是否覆盖。',
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _text,
            readOnly: exporting,
            enabled: !_working,
            minLines: 3,
            maxLines: 5,
          ),
          if (_status != null) _failed ? _ErrorText(_status!) : Text(_status!),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('关闭'),
              ),
              FilledButton(
                onPressed: _working ? null : _apply,
                child: Text(
                  widget.legacy
                      ? '预览导入'
                      : exporting
                      ? '复制 JSON'
                      : '合并导入',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      message,
      style: TextStyle(color: RoseTheme.colorsOf(context).error),
    ),
  );
}
