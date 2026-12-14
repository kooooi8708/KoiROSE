import 'dart:convert';

import 'remarks.dart';

class ForgePreview {
  final Map<String, UserRemark> additions;
  final int existing;
  final int invalid;
  ForgePreview(this.additions, this.existing, this.invalid);
}

/// Forge stores its roaming configuration as JSON at the iirose.com origin.
/// StorageHost cannot read that origin. Only a private copy can be probed.
class ForgeAdapter {
  static const fileName = 'roamingConfig.json';
  static const maxUnits = 2000000;
  static const accessHint =
      'Windows 扩展无权读取浏览器目录，Android 应用沙箱隔离了浏览器数据。请粘贴含 userRemark 的 JSON，或用离线工具选择配置文件并复制结果。';
  static final _tokens = RegExp(r'"(?:[^"\\]|\\.)*"\s*:?|[{}\[\]]');

  static String decodeFile(List<int> bytes) {
    if (bytes.length > maxUnits * 4) throw const FormatException('配置文件过大。');
    return utf8.decode(bytes);
  }

  // jsonDecode silently drops the first occurrence of duplicate object keys.
  static void _checkKeys(String source) {
    final stack = <Set<String>>[];
    for (final m in _tokens.allMatches(source)) {
      final part = m.group(0)!;
      if (part == '{' || part == '[') {
        stack.add(<String>{});
      } else if (part == '}' || part == ']') {
        stack.removeLast();
      } else if (part.endsWith(':')) {
        final key = jsonDecode(part.substring(0, part.length - 1)) as String;
        if (!stack.last.add(key))
          throw const FormatException('JSON 包含重复键，请核对 UID。');
      }
    }
  }

  static ForgePreview preview(String source, Iterable<UserRemark> current) {
    if (source.length > maxUnits)
      throw const FormatException('配置过大，请只导出 userRemark。');
    if (source.startsWith('\ufeff')) source = source.substring(1);
    dynamic root;
    try {
      root = jsonDecode(source);
    } on FormatException {
      throw const FormatException('JSON 格式错误，请检查文件内容。');
    }
    if (root is! Map || root['userRemark'] is! Map)
      throw const FormatException('未找到 userRemark 对象，请使用旧版漫游配置。');
    _checkKeys(source);
    final notes = root['userRemark'] as Map;
    final seen = <String>{};
    for (final item in current) {
      seen.add(item.uid);
    }
    int invalid = 0, existing = 0;
    final additions = <String, UserRemark>{};
    for (final uid in notes.keys) {
      final value = notes[uid];
      if (uid is! String ||
          !validUid(uid) ||
          value is! String ||
          !validRemark(value) ||
          value.trim().isEmpty) {
        invalid++;
        continue;
      }
      if (seen.contains(uid)) {
        existing++;
        continue;
      }
      additions[uid] = UserRemark(uid, value.trim(), '');
    }
    return ForgePreview(additions, existing, invalid);
  }
}
