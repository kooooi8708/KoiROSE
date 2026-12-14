import 'dart:convert';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rose_ext/rose_ext.dart';
import 'package:koirose_user_remarks/main.dart';
import 'package:koirose_user_remarks/forge_wire.dart';
import 'package:koirose_user_remarks/store.dart';
import 'package:koirose_user_remarks/remarks.dart';

import 'forge_test.dart' show Host;
import 'user_remarks_test.dart' show TestUser, TestContext, app;

List<int> str(String text) {
  final b = utf8.encode(text);
  return [128 + b.length, ...b];
}

String reply(String id) => base64Encode([
  4,
  132,
  ...str('plug'),
  3,
  ...str('forge'),
  ...str('type'),
  3,
  ...str('syncConfigCB'),
  ...str('id'),
  3,
  ...str(id),
  ...str('storageObject'),
  4,
  130,
  ...str('ignore'),
  5,
  8,
  9,
  0,
  ...str('userRemark'),
  4,
  130,
  ...str('001'),
  3,
  ...str('甲'),
  ...str('002'),
  14,
  137,
]);
String packet(String body, String tail) =>
    'iiroseForge:${body.length.toRadixString(36)},$body$tail:end';

class MockUser extends TestUser {
  @override
  RoseUser get self => const RoseUser(uid: 'me', name: 'test');
}

class Crypto implements CryptoHost {
  @override
  Uint8List randomBytes(int length) => Uint8List(length);
  @override
  dynamic noSuchMethod(Invocation x) => super.noSuchMethod(x);
}

class Messages implements MessageHost {
  final rows = <RoseMessageRef>[];
  int sends = 0;
  @override
  List<RoseMessageRef> recentPrivate(String peerUid, {int limit = 50}) => rows;
  @override
  Future<void> sendPrivate(String uid, String text) async {
    expect(uid, 'me');
    expect(text, configRequest('0' * 32));
    sends++;
    final data = reply('0' * 32);
    for (final i in [1, 1, 0]) {
      rows.add(
        RoseMessageRef(
          id: '$i',
          senderUid: 'me',
          peerUid: 'me',
          senderName: 'me',
          target: MessageTarget.private,
          text: packet(
            i == 1 ? data.substring(40) : data.substring(0, 40),
            'test,slice,$i,2,aa',
          ),
        ),
      );
    }
  }

  @override
  dynamic noSuchMethod(Invocation x) => super.noSuchMethod(x);
}

class Online extends Host {
  @override
  final MockUser user = MockUser();
  @override
  final Messages message = Messages();
  @override
  final Crypto crypto = Crypto();
}

void main() {
  test('wrong id, missing slices and malformed data do not import', () {
    final inbox = Inbox('abc');
    expect(inbox.accept(packet(reply('other'), ',single')), isNull);
    expect(inbox.accept(packet('abcd', 'group,slice,1,2,a')), isNull);
    expect(inbox.accept(packet('abcd', 'group,slice,2,2,a')), isNull);
    expect(inbox.accept(packet('bad!', ',single')), isNull);
    expect(
      inbox.accept(packet(reply('abc'), ',single')),
      '{"userRemark":{"001":"甲","002":"甲"}}',
    );
  });
  testWidgets(
    'request consent, self UID, reordered fragments and restore snapshot',
    (tester) async {
      final host = Online();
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
            builder: (context) => settings.builder(context, isMobile: true),
          ),
        ),
      );
      await tester.tap(find.text('从旧版导入'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('自动拉取旧版备注'));
      await tester.pumpAndSettle();
      expect(host.message.sends, 0);
      host.ui.approve = true;
      await tester.tap(find.text('自动拉取旧版备注'));
      await tester.pumpAndSettle();
      expect(host.message.sends, 1);
      expect(host.storage.writes, [migrationBackupKey, remarksStorageKey]);
      expect(
        decodeRemarks(
          host.storage.values[remarksStorageKey] as String,
        )['002']?.remark,
        '甲',
      );
    },
  );
}
