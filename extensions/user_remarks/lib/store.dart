import 'package:flutter/foundation.dart';
import 'package:rose_ext/rose_ext.dart';

import 'remarks.dart';
import 'forge_adapter.dart';

const String remarksStorageKey = 'remarks.v1';

// New plugin-owned slot. Never write to the Forge file or browser storage.
const String migrationBackupKey = 'remarks.backup.beforeImport.v1';

class RemarksStore extends ChangeNotifier {
  RemarksStore(this._storage) {
    try {
      final raw = _storage.get<Object?>(remarksStorageKey);
      if (raw != null) {
        if (raw is! String) throw const FormatException('Unexpected type');
        _remarks = decodeRemarks(raw);
        _saved = raw;
      }
    } catch (_) {
      loadFailed = true;
    }
  }

  final StorageHost _storage;
  Map<String, UserRemark> _remarks = <String, UserRemark>{};
  String? _saved;
  bool _active = true;
  bool _saving = false;
  bool loadFailed = false;

  bool get active => _active;
  Iterable<UserRemark> get entries => _remarks.values;

  UserRemark? find(String uid) => _remarks[uid];
  String exportJson() => encodeRemarks(_remarks);

  Future<String?> change({
    required String uid,
    required String remark,
    required String originalName,
    required UserRemark? previous,
  }) async {
    final error = _writeError();
    if (error != null) return error;
    if (!validUid(uid)) return '此用户没有可用的 UID。';
    if (_remarks[uid] != previous) return '这条备注已更新，请重新打开编辑。';

    final text = remark.trim();
    final updated = Map<String, UserRemark>.of(_remarks);
    if (text.isEmpty) {
      updated.remove(uid);
    } else {
      if (!validRemark(text)) return '请输入一行简短的备注。';
      updated[uid] = UserRemark(uid, text, rememberName(originalName));
    }
    return await _commit(updated);
  }

  Future<String?> merge(Map<String, UserRemark> imported) async {
    final error = _writeError();
    if (error != null) return error;
    final updated = Map<String, UserRemark>.of(_remarks);
    updated.addAll(imported);
    return await _commit(updated, backup: true);
  }

  Future<String?> readPrivateCopy() async {
    final bytes = await _storage.readFile(ForgeAdapter.fileName);
    if (bytes == null) return null;
    return ForgeAdapter.decodeFile(bytes);
  }

  Future<String?> migrate(ForgePreview plan, String expected) async {
    final error = _writeError();
    if (error != null) return error;
    if (expected != exportJson()) return '备注已变化，请重新预览。';
    final updated = Map<String, UserRemark>.of(_remarks);
    for (final row in plan.additions.values) {
      if (updated.containsKey(row.uid)) return '备注已变化，请重新预览。';
      updated[row.uid] = row;
    }
    if (updated.length == _remarks.length) return '没有新增备注。';
    return await _commit(updated, backup: true);
  }

  String? backupJson() => _storage.get<String>(migrationBackupKey);

  Future<String?> restore(String selected, String expected) async {
    final error = _writeError();
    if (error != null) return error;
    if (expected != exportJson() || selected != backupJson())
      return '备注或备份已变化，请重试。';
    return await _commit(decodeRemarks(selected));
  }

  String? _writeError() {
    if (!_active) return '扩展已停用。';
    if (loadFailed) return '本地备注读取失败，已暂停写入以保留原数据。';
    if (_saving) return '正在保存，请稍后重试。';
    return null;
  }

  Future<String?> _commit(
    Map<String, UserRemark> updated, {
    bool backup = false,
  }) async {
    if (updated.length > maxRemarks) return '最多可存储 1000 条备注。';
    _saving = true;
    try {
      final encoded = encodeRemarks(updated);
      if (_storage.get<Object?>(remarksStorageKey) != _saved)
        return '本机数据已变化，请重新加载扩展。';
      if (backup) {
        final previous = exportJson();
        try {
          await _storage.set(migrationBackupKey, previous);
          if (!_active) return '扩展已停用。';
          if (backupJson() != previous) return '备份校验失败，已取消导入。';
        } catch (_) {
          return '备份失败，已取消导入。请检查存储空间。';
        }
        if (_storage.get<Object?>(remarksStorageKey) != _saved)
          return '数据已变化，已取消导入。';
      }
      await _storage.set(remarksStorageKey, encoded);
      _saved = encoded;
      if (!_active) return '扩展已停用。';
      _remarks = updated;
    } catch (_) {
      return '备注写入失败，请重试。';
    } finally {
      _saving = false;
    }
    notifyListeners();
    return null;
  }

  @override
  void dispose() {
    if (!_active) return;
    _active = false;
    _remarks.clear();
    notifyListeners();
    super.dispose();
  }
}
