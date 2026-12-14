import 'locales.dart';

// The published rosex bindings export this Material library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:rose_ext/rose_ext.dart';
import 'package:rose_ext/ui.dart';

import 'remarks.dart';
import 'forge_adapter.dart';
import 'forge_wire.dart';
import 'store.dart';

Widget guardedRemarkView(RemarksStore store, Widget Function() buildChild) {
  return ListenableBuilder(
    listenable: store,
    builder: (BuildContext context, Widget? content) {
      if (store.active) return buildChild();
      return Padding(
        padding: EdgeInsets.all(16),
        child: Text(remarkText('inactive')),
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
      title: remarkText('edit'),
      maxDialogWidth: 440,
      builder: (BuildContext modalContext) => guardedRemarkView(
        store,
        () => _RemarkEditor(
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
        ui.toast(remarkText('noBackup'));
        return;
      }
      final count = readBook(saved).rows.length;
      final before = store.exportJson();
      final confirmed = await ui.confirm(
        context,
        title: original
            ? remarkText('upgradeTitle')
            : remarkText('restoreTitle'),
        message: remarkText('replace', ['${store.entries.length}', '$count']),
        confirmLabel: remarkText('restore'),
        destructive: true,
      );
      if (!mounted || !store.active || !confirmed) return;
      final error = await store.restore(saved, before, original);
      if (mounted && store.active) ui.toast(error ?? remarkText('restored'));
    } catch (_) {
      if (mounted && store.active) ui.toast(remarkText('broken'));
    }
  }

  Future<void> _transfer(bool exporting, {bool legacy = false}) async {
    final store = widget.store;
    if (!store.active) return;
    await widget.host.ui.showModal<void>(
      context,
      title: legacy
          ? remarkText('legacy')
          : exporting
          ? remarkText('exportTitle')
          : remarkText('importTitle'),
      builder: (BuildContext modalContext) => guardedRemarkView(
        store,
        () => _RemarkTransfer(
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
                    ? remarkText('notFound')
                    : (_showRoom
                          ? remarkText('emptyRoom')
                          : remarkText('empty')),
              ),
            ],
          );
        }
        return ListView.builder(
          itemCount: rows.length,
          itemBuilder: (BuildContext context, int index) {
            final row = rows[index];
            final original = row.originalName.isEmpty
                ? remarkText('unknown')
                : row.originalName;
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
                    : remarkText('details', ['$original', '${row.uid}']),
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
          return Padding(
            padding: EdgeInsets.all(16),
            child: Text(remarkText('protected')),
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
                        child: Text(
                          [
                            remarkText('only'),
                            remarkText('first'),
                            remarkText('last'),
                          ][store.mode],
                        ),
                      ),
                      ChoiceChip(
                        label: Text(remarkText('saved')),
                        selected: !_showRoom,
                        onSelected: (bool _) => _selectRoom(false),
                      ),
                      ChoiceChip(
                        label: Text(remarkText('room')),
                        selected: _showRoom,
                        onSelected: (bool _) => _selectRoom(true),
                      ),
                      if (_showRoom)
                        IconButton(
                          tooltip: remarkText('refresh'),
                          icon: const Icon(RoseIcons.refresh),
                          onPressed: _refresh,
                        ),
                      TextButton(
                        onPressed: () => _transfer(false, legacy: true),
                        child: Text(remarkText('legacy')),
                      ),
                      TextButton(
                        onPressed: () => _restore(),
                        child: Text(remarkText('backup')),
                      ),
                      TextButton(
                        onPressed: () => _restore(true),
                        child: Text(remarkText('snapshot')),
                      ),
                      TextButton(
                        onPressed: () => _transfer(false),
                        child: Text(remarkText('import')),
                      ),
                      TextButton(
                        onPressed: () => _transfer(true),
                        child: Text(remarkText('export')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  RoseSearchField(
                    controller: _search,
                    hintText: remarkText('search'),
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
        _error = remarkText('invalidText');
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
    final name = widget.originalName.isEmpty
        ? remarkText('unknown')
        : widget.originalName;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(remarkText('original', ['$name'])),
          Text('UID  ${widget.uid}'),
          const SizedBox(height: 12),
          Text(remarkText('local')),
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
                  child: Text(remarkText('delete')),
                ),
              TextButton(
                onPressed: _working ? null : () => Navigator.of(context).pop(),
                child: Text(remarkText('cancel')),
              ),
              FilledButton(
                onPressed: _working ? null : () => _submit(false),
                child: Text(remarkText('save')),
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
        _showStatus(remarkText('noFile'), false);
        return;
      }
      final preview = ForgeAdapter.preview(source, widget.store.entries);
      // Keep unrelated Forge settings out of the editable text field.
      _privateSource = source;
      _showStatus(remarkText('file', ['${preview.additions.length}']), false);
    } on FormatException catch (e) {
      _showStatus(remarkText('badFile', ['${e.message}']), true);
    } catch (_) {
      _showStatus(remarkText('noAccess'), true);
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
    String failure = remarkText('account');
    try {
      final uid = host.user.self?.uid ?? '';
      if (uid.isEmpty) {
        _showStatus(failure, true);
        return;
      }
      final ok = await host.ui.confirm(
        context,
        title: remarkText('ask'),
        message: remarkText('privacy'),
        confirmLabel: remarkText('send'),
      );
      if (!mounted || !widget.store.active) return;
      if (!ok) {
        _showStatus(remarkText('notSent'), false);
        return;
      }
      failure = remarkText('readChat');
      final seen = <String>{};
      for (final m in host.message.recentPrivate(uid, limit: 100)) {
        if (m.text.startsWith('iiroseForge:')) seen.add(m.text);
      }
      failure = remarkText('request');
      String id = '';
      for (final b in host.crypto.randomBytes(16)) {
        id += b.toRadixString(16).padLeft(2, '0');
      }
      final box = Inbox(id);
      final request = configRequest(id);
      if (host.user.self?.uid != uid) {
        _showStatus(remarkText('switched'), true);
        return;
      }
      failure = remarkText('sendError');
      await host.message.sendPrivate(uid, request);
      failure = remarkText('replyError');
      for (int step = 0; step < 35; step++) {
        if (!mounted || !widget.store.active) return;
        if (host.user.self?.uid != uid) {
          _showStatus(remarkText('stop'), true);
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
          _status = remarkText('waiting', ['${35 - step}', '${box.progress}']);
          _failed = false;
        });
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      _showStatus(
        box.progress.isNotEmpty
            ? remarkText('partial', ['${box.progress}'])
            : box.issue.isNotEmpty
            ? box.issue
            : remarkText('timeout'),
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
        _showStatus(remarkText('paste'), true);
        return;
      }
      final before = store.exportJson();
      final preview = ForgeAdapter.preview(source, store.entries);
      final count = preview.additions.length;
      final stats = remarkText('stats', [
        '$count',
        '${preview.existing}',
        '${preview.invalid}',
      ]);
      if (count == 0) {
        _showStatus(stats, false);
        return;
      }
      if (store.entries.length + count > maxRemarks) {
        _showStatus(remarkText('limit', ['$stats']), true);
        return;
      }
      final ok = await widget.host.ui.confirm(
        context,
        title: remarkText('confirm'),
        message: remarkText('policy', ['$stats']),
        confirmLabel: remarkText('confirm'),
      );
      if (!mounted || !store.active) return;
      if (!ok) {
        _showStatus(remarkText('unchanged'), false);
        return;
      }
      if (owner != null && widget.host.user.self?.uid != owner) {
        _showStatus(remarkText('abort'), true);
        return;
      }
      final error = await store.migrate(preview, before);
      if (error == null && mounted && store.active) {
        _text.clear();
        _privateSource = null;
      }
      _showStatus(error ?? remarkText('success', ['$count']), error != null);
    } on FormatException catch (e) {
      _showStatus(e.message, true);
    } catch (_) {
      _showStatus(remarkText('error'), true);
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
        _showStatus(remarkText('copied'), false);
      } catch (_) {
        _showStatus(remarkText('copyError'), true);
      }
      return;
    }

    Map<String, UserRemark> imported;
    try {
      imported = decodeRemarks(_text.text.trim());
    } catch (_) {
      _showStatus(remarkText('invalid'), true);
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
        title: remarkText('conflict'),
        message: remarkText('overwriteHint', ['$conflicts']),
        confirmLabel: remarkText('overwrite'),
        destructive: true,
      );
      if (!mounted || !store.active) return;
      if (before != store.exportJson()) {
        _showStatus(remarkText('retry'), true);
        return;
      }
      if (!overwrite) {
        _showStatus(remarkText('cancelled'), false);
        return;
      }
    }
    final result = await widget.store.merge(imported);
    if (result != null) {
      _showStatus(result, true);
    } else {
      if (mounted && widget.store.active) _text.clear();
      _showStatus(remarkText('imported', ['${imported.length}']), false);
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
              child: Text(remarkText('fetch')),
            ),
          if (widget.legacy) const SizedBox(height: 8),
          Text(
            widget.legacy
                ? remarkText('manual')
                : exporting
                ? remarkText('exportHint')
                : remarkText('importHint'),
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
                child: Text(remarkText('close')),
              ),
              FilledButton(
                onPressed: _working ? null : _apply,
                child: Text(
                  widget.legacy
                      ? remarkText('preview')
                      : exporting
                      ? remarkText('copy')
                      : remarkText('merge'),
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
