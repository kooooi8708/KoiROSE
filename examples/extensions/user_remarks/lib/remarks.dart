import 'locales.dart';

import 'dart:convert';

const int maxRemarks = 1000;
const int maxRemarkUnits = 200;
const int _maxUidUnits = 128;
const int _maxNameUnits = 256;
const int _maxJsonUnits = 2000000;
const String _format = 'koirose-user-remarks';

class UserRemark {
  const UserRemark(this.uid, this.remark, this.originalName);

  final String uid;
  final String remark;
  final String originalName;
}

bool validUid(String uid) =>
    uid.isNotEmpty &&
    uid.length <= _maxUidUnits &&
    !_hasControl(uid) &&
    uid == uid.trim();

bool validRemark(String remark) =>
    remark.isNotEmpty &&
    remark.length <= maxRemarkUnits &&
    !_hasControl(remark);

bool _hasControl(String value) {
  for (var i = 0; i < value.length; i++) {
    final n = value.codeUnitAt(i);
    if (n < 32 || (n >= 127 && n <= 159) || n == 8232 || n == 8233) {
      return true;
    }
  }
  return false;
}

String rememberName(String name) {
  final trimmed = name.trim();
  return trimmed.length <= _maxNameUnits && !_hasControl(trimmed)
      ? trimmed
      : '';
}

String encodeRemarks(Map<String, UserRemark> remarks) {
  final rows = <Map<String, Object?>>[];
  for (final row in remarks.values) {
    rows.add(<String, Object?>{
      'uid': row.uid,
      'remark': row.remark,
      'originalName': row.originalName,
    });
  }
  return jsonEncode(<String, Object?>{
    'format': _format,
    'version': 1,
    'remarks': rows,
  });
}

Map<String, UserRemark> decodeRemarks(String source) {
  if (source.length > _maxJsonUnits) {
    throw FormatException(remarkText('tooLong'));
  }
  final Object? decoded = jsonDecode(source);
  if (decoded is! Map ||
      decoded['format'] != _format ||
      decoded['version'] is! int ||
      decoded['version'] != 1) {
    throw FormatException(remarkText('version'));
  }
  final Object? rows = decoded['remarks'];
  if (rows is! List || rows.length > maxRemarks) {
    throw FormatException(remarkText('rows'));
  }

  final result = <String, UserRemark>{};
  for (var i = 0; i < rows.length; i++) {
    final Object? row = rows[i];
    if (row is! Map) {
      throw FormatException(remarkText('row', ['${i + 1}']));
    }
    final Object? uid = row['uid'];
    final Object? rawRemark = row['remark'];
    final Object? rawName = row['originalName'];
    if (uid is! String ||
        !validUid(uid) ||
        rawRemark is! String ||
        !validRemark(rawRemark.trim()) ||
        rawName is! String ||
        rawName != rememberName(rawName)) {
      throw FormatException(remarkText('rowData', ['${i + 1}']));
    }
    if (result.containsKey(uid)) {
      throw FormatException(remarkText('rowUid', ['${i + 1}']));
    }
    result[uid] = UserRemark(uid, rawRemark.trim(), rawName);
  }
  return result;
}

// The subscription version 1.0.1 stores one JSON book per signed-in UID.
class AccountBook {
  final Map<String, UserRemark> rows;
  final int mode;
  AccountBook(this.rows, this.mode);
}

AccountBook readBook(String raw) {
  final data = jsonDecode(raw);
  if (data is! Map ||
      data.length != 3 ||
      data['remarks'] is! Map ||
      data['names'] is! Map)
    throw FormatException(remarkText('book'));
  final mode = data['mode'];
  if (mode is! int || mode < 0 || mode > 2)
    throw FormatException(remarkText('mode'));
  final names = data['names'] as Map;
  final notes = data['remarks'] as Map;
  final rows = <String, UserRemark>{};
  for (final key in notes.keys) {
    final text = notes[key];
    final name = names[key] ?? '';
    if (key is! String ||
        !validUid(key) ||
        text is! String ||
        text.isEmpty ||
        text.length > 200 ||
        name is! String)
      throw FormatException(remarkText('record'));
    rows[key] = UserRemark(key, text, name);
  }
  return AccountBook(rows, mode);
}

String writeBook(Map<String, UserRemark> rows, int mode) {
  final notes = <String, String>{};
  final names = <String, String>{};
  for (final row in rows.values) {
    notes[row.uid] = row.remark;
    if (row.originalName.isNotEmpty) names[row.uid] = row.originalName;
  }
  return jsonEncode({'remarks': notes, 'names': names, 'mode': mode});
}

String aliasFor(String original, String note, int mode) {
  if (original.isEmpty || original == note) return note;
  if (mode == 1) return '$note（$original）';
  if (mode == 2) return '$original（$note）';
  return note;
}
