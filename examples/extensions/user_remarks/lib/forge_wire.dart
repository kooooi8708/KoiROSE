import 'locales.dart';

import 'dart:convert';

// JSOBin short strings use UTF-8 byte lengths with the high stop bit set.
String configRequest(String id) {
  final bytes = <int>[4, 131];
  for (final key in ['plug', 'type', 'id']) {
    final value = key == 'plug'
        ? 'forge'
        : key == 'type'
        ? 'syncConfigRQ'
        : id;
    final data = utf8.encode(value);
    if (data.length > 127) throw FormatException(remarkText('longId'));
    bytes.add(128 + key.length);
    bytes.addAll(key.codeUnits);
    bytes.add(3);
    bytes.add(128 + data.length);
    bytes.addAll(data);
  }
  final body = base64Encode(bytes);
  return 'iiroseForge:${body.length.toRadixString(36)},$body,single:end';
}

// Only plain data is supported. No class instantiation or function decoding.
class ForgeReader {
  final List<int> bytes;
  int pos = 0;
  final refs = <Object?>[];
  ForgeReader(this.bytes);
  int byte() {
    if (pos >= bytes.length) throw FormatException(remarkText('truncated'));
    return bytes[pos++];
  }

  int vint() {
    int value = 0;
    for (int shift = 0; shift <= 28; shift += 7) {
      final b = byte();
      value += (b % 128) << shift;
      if (b >= 128) return value;
    }
    throw FormatException(remarkText('length'));
  }

  String string() {
    final length = vint();
    final end = pos + length;
    if (end > bytes.length) throw FormatException(remarkText('text'));
    final result = utf8.decode(bytes.sublist(pos, end));
    pos = end;
    return result;
  }

  Object? read(int depth) {
    if (depth > 48 || refs.length > 60000)
      throw FormatException(remarkText('depth'));
    final kind = byte();
    final index = refs.length;
    refs.add(null);
    Object? value;
    if (kind == 3) {
      value = string();
    } else if (kind == 4) {
      final map = <String, Object?>{};
      final count = vint();
      for (int i = 0; i < count; i++) {
        final name = string();
        if (map.containsKey(name)) throw FormatException(remarkText('field'));
        map[name] = read(depth + 1);
      }
      value = map;
    } else if (kind == 5) {
      while (pos < bytes.length && bytes[pos] != 0) {
        read(depth + 1);
      }
      byte();
    } else if (kind == 14) {
      final ref = vint();
      if (ref >= index) throw FormatException(remarkText('reference'));
      value = refs[ref];
    } else if (kind == 1) {
      vint();
    } else if (kind == 2) {
      pos += 8;
    } else if (kind != 7 && kind != 8 && kind != 9 && kind != 11) {
      throw FormatException(remarkText('type'));
    }
    refs[index] = value;
    return value;
  }
}

String? extractNotes(String body, String id) {
  final reader = ForgeReader(base64Decode(body));
  final root = reader.read(0);
  if (reader.pos != reader.bytes.length ||
      root is! Map ||
      root['plug'] != 'forge' ||
      root['type'] != 'syncConfigCB' ||
      root['id'] != id)
    return null;
  final config = root['storageObject'];
  if (config is! Map || config['userRemark'] is! Map)
    throw FormatException(remarkText('table'));
  final notes = <String, String>{};
  final entries = config['userRemark'] as Map;
  for (final k in entries.keys) {
    final v = entries[k];
    notes[k as String] = v is String ? v : '';
  }
  return jsonEncode({'userRemark': notes});
}

class PacketGroup {
  final int total;
  final String time;
  final parts = <int, String>{};
  PacketGroup(this.total, this.time);
}

class Inbox {
  final String id;
  final groups = <String, PacketGroup>{};
  final done = <String>{};
  String issue = '';
  String progress = '';
  Inbox(this.id);
  String? accept(String text) {
    if (text.length > 8500 ||
        !text.startsWith('iiroseForge:') ||
        !text.endsWith(':end'))
      return null;
    try {
      final comma = text.indexOf(',');
      final size = int.parse(text.substring(12, comma), radix: 36);
      if (size < 1 || size > 8192) throw const FormatException();
      final end = comma + 1 + size;
      final part = text.substring(comma + 1, end);
      final meta = text.substring(end, text.length - 4).split(',');
      if (meta.length == 2 && meta[0].isEmpty && meta[1] == 'single')
        return extractNotes(part, id);
      if (meta.length != 5 || meta[1] != 'slice' || meta[0].isEmpty)
        throw const FormatException();
      final key = meta[0];
      if (done.contains(key)) return null;
      final i = int.parse(meta[2], radix: 36);
      final n = int.parse(meta[3], radix: 36);
      if (n < 1 || n > 50 || i < 0 || i >= n || meta[4].isEmpty)
        throw const FormatException();
      if (!groups.containsKey(key)) {
        if (groups.length >= 4) throw const FormatException();
        groups[key] = PacketGroup(n, meta[4]);
      }
      final group = groups[key]!;
      if (group.total != n ||
          group.time != meta[4] ||
          (group.parts.containsKey(i) && group.parts[i] != part))
        throw const FormatException();
      group.parts[i] = part;
      progress = remarkText('progress', ['${group.parts.length}', '$n']);
      if (group.parts.length < n) return null;
      final chunks = <String>[];
      for (int j = 0; j < n; j++) {
        chunks.add(group.parts[j]!);
      }
      groups.remove(key);
      done.add(key);
      progress = '';
      return extractNotes(chunks.join(''), id);
    } catch (_) {
      issue = remarkText('packet');
      return null;
    }
  }
}
