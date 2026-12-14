import 'dart:convert';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koirose_user_remarks/main.dart';
import 'package:koirose_user_remarks/forge_adapter.dart';
import 'package:koirose_user_remarks/remarks.dart';
import 'package:koirose_user_remarks/store.dart';
import 'package:rose_ext/rose_ext.dart';

import 'user_remarks_test.dart'
    show TestStorage, TestHost, TestContext, TestUi, app;

const sample =
    '{"userRemark":{"001":"保留","1":"甲","ABC":"乙","bad":1,"empty":"  "},"myAccountList":["ignored"]}';

class Files extends TestStorage {
  bool failed = false;
  bool changed = false;
  String? source;
  final writes = <String>[];
  @override
  Future<Uint8List?> readFile(String path) async {
    expect(path, 'roamingConfig.json');
    return source == null ? null : Uint8List.fromList(utf8.encode(source!));
  }

  @override
  Future<void> set(String key, Object? value) async {
    writes.add(key);
    if (key == 'beforeImport:me' && failed) throw StateError('disk full');
    await super.set(key, value);
    if (key == 'beforeImport:me' && changed) values['book:me'] = 'other';
  }
}

class Ui extends TestUi {
  bool approve = false;
  String messageText = '';
  @override
  void toast(String message) {
    messageText = message;
  }

  @override
  Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = '确定',
    bool destructive = false,
  }) async {
    messageText = message;
    return approve;
  }
}

class Host extends TestHost {
  @override
  final Files storage = Files();
  @override
  final Ui ui = Ui();
}

void main() {
  test('Forge keys and nested configuration are validated without leaking other fields', () {
    final p = ForgeAdapter.preview('\ufeff$sample', [
      const UserRemark('001', '本机', '姓名'),
    ]);
    expect(p.additions.keys, ['1', 'ABC']);
    expect(p.invalid, 2);
    expect(p.existing, 1);
    for (final input in [
      '{',
      '{}',
      '[]',
      '{"userRemark":[]}',
      r'{"userRemark":{"1":"a","\u0031":"b"}}',
    ]) {
      expect(() => ForgeAdapter.preview(input, []), throwsFormatException);
    }
    final bad = jsonEncode({
      'userRemark': {'': 'x', ' a': 'b', 'x': 'a\nb', 'z': 'c' * 201},
    });
    expect(ForgeAdapter.preview(bad, []).invalid, 4);
  });
  test(
    'backup failure, changed data and stale preview cannot overwrite records',
    () async {
      final files = Files();
      final store = RemarksStore(files, 'me', () => 'me');
      final before = store.exportJson();
      final p = ForgeAdapter.preview(sample, store.entries);
      files.failed = true;
      expect(await store.migrate(p, before), contains('备份失败'));
      expect(files.values, isEmpty);
      files.failed = false;
      files.changed = true;
      expect(await store.migrate(p, before), contains('变化'));
      expect(files.values['book:me'], 'other');
      expect(await store.migrate(p, 'old'), contains('变化'));
      expect(files.writes, ['beforeImport:me', 'beforeImport:me']);
      store.dispose();
    },
  );
  test('capacity checked before backup', () async {
    final files = Files();
    final store = RemarksStore(files, 'me', () => 'me');
    final raw = jsonEncode({
      'userRemark': {for (int i = 0; i <= maxRemarks; i++) '$i': 'x'},
    });
    expect(
      await store.migrate(ForgeAdapter.preview(raw, []), store.exportJson()),
      contains('1000'),
    );
    expect(files.writes, isEmpty);
    store.dispose();
  });
  for (final auto in [true, false]) {
    testWidgets(
      'preview, cancel, confirm, restart, restore (private copy $auto)',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = auto
            ? const Size(1100, 720)
            : const Size(360, 740);
        addTearDown(tester.view.reset);
        final host = Host();
        final before = writeBook({
          '001': const UserRemark('001', '本机', '姓名'),
        }, 0);
        host.storage.values['book:me'] = before;
        if (auto) host.storage.source = sample;
        final ctx = TestContext(host);
        createPlugin().activate(ctx);
        addTearDown(ctx.dispose);
        addTearDown(host.room.close);
        final settings = ctx.slots.value<SettingsPageContribution>(
          Slots.settingsPages,
        );
        await tester.pumpWidget(
          app(
            Builder(
              builder: (context) => settings.builder(context, isMobile: !auto),
            ),
          ),
        );
        await tester.tap(find.text('从旧版导入'));
        await tester.pumpAndSettle();
        if (auto) {
          expect(find.textContaining('可导入 2 条'), findsOneWidget);
        } else {
          expect(find.textContaining('未找到 roamingConfig'), findsOneWidget);
          await tester.enterText(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            ),
            sample,
          );
        }
        await tester.tap(find.text('预览导入'));
        await tester.pumpAndSettle();
        expect(host.storage.writes, isEmpty);
        expect(host.ui.messageText, contains('新增 2 条'));
        host.ui.approve = true;
        await tester.tap(find.text('预览导入'));
        await tester.pumpAndSettle();
        expect(host.storage.writes, [
          'beforeUpgrade120:me',
          'beforeImport:me',
          'book:me',
        ]);
        final reloaded = RemarksStore(host.storage, 'me', () => 'me');
        expect(reloaded.find('001')?.remark, '本机');
        expect(reloaded.find('1')?.remark, '甲');
        expect(reloaded.backupJson(), before);
        expect(decodeRemarks(reloaded.exportJson()).length, 3);
        reloaded.dispose();
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('恢复备份'));
        await tester.pumpAndSettle();
        expect(host.storage.values['book:me'], before);
        expect(host.storage.source, auto ? sample : null);
      },
    );
  }
}
