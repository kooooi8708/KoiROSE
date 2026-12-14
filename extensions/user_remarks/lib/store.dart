import 'package:flutter/foundation.dart';
import 'package:rose_ext/rose_ext.dart';

import 'remarks.dart';
import 'forge_adapter.dart';

class RemarksStore extends ChangeNotifier {
  final String owner;
  final String Function() currentOwner;
  String get remarksStorageKey => 'book:$owner';
  String get migrationBackupKey => 'beforeImport:$owner';
  String get originalKey => 'beforeUpgrade120:$owner';
  int mode = 0;
  RemarksStore(this._storage, this.owner, this.currentOwner) {
    if (!validUid(owner)) return;
    try {
      final raw = _storage.get<Object?>(remarksStorageKey);
      if (raw != null) {
        if (raw is! String) throw const FormatException('Unexpected type');
        final book = readBook(raw);
        _remarks = book.rows;
        mode = book.mode;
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

  bool get active => _active && validUid(owner) && currentOwner() == owner;
  Future<String?> nextMode() async {
    final error = _writeError();
    if (error != null) return error;
    return await _commit(_remarks, newMode: (mode + 1) % 3);
  }

  Iterable<UserRemark> get entries => _remarks.values;

  UserRemark? find(String uid) => active ? _remarks[uid] : null;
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

  String? backupJson([bool original = false]) =>
      _storage.get<String>(original ? originalKey : migrationBackupKey);

  Future<String?> restore(
    String selected,
    String expected, [
    bool original = false,
  ]) async {
    final error = _writeError();
    if (error != null) return error;
    if (expected != exportJson() || selected != backupJson(original))
      return '备注或备份已变化，请重试。';
    final old = readBook(selected);
    return await _commit(old.rows, newMode: old.mode);
  }

  String? _writeError() {
    if (!active) return '账号已变化或扩展已停用。';
    if (loadFailed) return '本地备注读取失败，已暂停写入以保留原数据。';
    if (_saving) return '正在保存，请稍后重试。';
    return null;
  }

  Future<String?> _commit(
    Map<String, UserRemark> updated, {
    bool backup = false,
    int? newMode,
  }) async {
    if (updated.length > maxRemarks && updated.length > _remarks.length)
      return '最多可存储 1000 条备注。';
    _saving = true;
    try {
      final encoded = writeBook(updated, newMode ?? mode);
      if (encoded.length > 1000000) return '备注已达到容量上限。';
      if (_saved != null && _storage.get<Object?>(originalKey) == null) {
        await _storage.set(originalKey, _saved);
        if (!active || _storage.get<Object?>(originalKey) != _saved)
          return '升级备份校验失败，已停止写入。';
      }
      if (_storage.get<Object?>(remarksStorageKey) != _saved)
        return '本机数据已变化，请重新加载扩展。';
      if (backup) {
        final previous = _saved ?? writeBook(_remarks, mode);
        try {
          await _storage.set(migrationBackupKey, previous);
          if (!active) return '账号已变化或扩展已停用。';
          if (backupJson() != previous) return '备份校验失败，已取消导入。';
        } catch (_) {
          return '备份失败，已取消导入。请检查存储空间。';
        }
        if (_storage.get<Object?>(remarksStorageKey) != _saved)
          return '数据已变化，已取消导入。';
      }
      await _storage.set(remarksStorageKey, encoded);
      _saved = encoded;
      if (!active) return '账号已变化或扩展已停用。';
      _remarks = updated;
      mode = newMode ?? mode;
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
