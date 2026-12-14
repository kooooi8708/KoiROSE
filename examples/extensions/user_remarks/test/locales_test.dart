// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koirose_user_remarks/locales.dart';
import 'package:koirose_user_remarks/main.dart';
import 'package:rose_ext/rose_ext.dart';

import 'user_remarks_test.dart' show TestHost, TestContext, app;

void main() {
  test('translations have matching keys and placeholders', () {
    final source = remarkPacks['zh_CN']!;
    List<String> params(String text) =>
        RegExp(r'\{\d+\}').allMatches(text).map((m) => m[0]!).toList()..sort();
    for (final code in ['zh_TW', 'en_US']) {
      final target = remarkPacks[code]!;
      expect(target.keys, unorderedEquals(source.keys));
      for (final key in source.keys) {
        expect(params(target[key]!), params(source[key]!), reason: key);
      }
    }
  });
  testWidgets('open settings and command follow host language', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final host = TestHost();
    final ctx = TestContext(host);
    createPlugin().activate(ctx);
    addTearDown(ctx.dispose);
    addTearDown(host.room.close);
    addTearDown(host.i18n.controller.close);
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
    host.i18n.change('en_US');
    await tester.pumpAndSettle();
    expect(find.text('Search remarks, names or UIDs'), findsOneWidget);
    expect(
      ctx.slots.value<RoseCommand>(Slots.paletteCommands).title,
      'Manage remarks',
    );
    host.i18n.change('zh_TW');
    await tester.pumpAndSettle();
    expect(find.text('搜尋備註、原暱稱或 UID'), findsOneWidget);
    expect(
      ctx.slots.value<MessageActionContribution>(Slots.messageActions).label,
      '設定備註',
    );
  });
}
