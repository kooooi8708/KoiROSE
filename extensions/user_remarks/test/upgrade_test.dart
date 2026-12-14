import 'package:flutter_test/flutter_test.dart';
import 'package:koirose_user_remarks/main.dart';
import 'package:koirose_user_remarks/store.dart';
import 'package:koirose_user_remarks/remarks.dart';
import 'package:rose_ext/rose_ext.dart';

import 'user_remarks_test.dart' show TestHost, TestContext, write;

void main() {
  const old = '{"remarks":{"001":"旧备注"},"names":{"001":"原名"},"mode":1}';
  test('1.0.1 exact book, mode, snapshot and stale account', () async {
    final h = TestHost();
    addTearDown(h.room.close);
    final db = h.storage.values;
    db['book:me'] = old;
    final s = RemarksStore(h.storage, 'me', () => h.user.uid);
    expect(s.find('001')?.remark, '旧备注');
    expect(s.mode, 1);
    expect(db.length, 1);
    expect(await s.nextMode(), isNull);
    expect(db['beforeUpgrade120:me'], old);
    expect(readBook(db['book:me'] as String).mode, 2);
    expect(await s.restore(old, s.exportJson(), true), isNull);
    expect(s.mode, 1);
    expect(db['book:me'], old);
    h.user.uid = 'other';
    expect(s.find('001'), isNull);
    expect(await write(s, '002', '不可写'), isNotNull);
    expect(db.containsKey('book:other'), false);
    s.dispose();
  });
  test('hook follows account switch and login state', () {
    final h = TestHost();
    addTearDown(h.room.close);
    h.storage.values['book:me'] = old;
    h.storage.values['book:other'] = old
        .replaceFirst('旧备注', '同事')
        .replaceFirst('"mode":1', '"mode":2');
    final ctx = TestContext(h);
    createPlugin().activate(ctx);
    addTearDown(ctx.dispose);
    final look = ctx.middleware(Hooks.userLook);
    String name() => look(
      const RoseUser(uid: '001', name: '原名'),
      (u) => UserLook(name: u.name),
    ).name;
    expect(name(), '旧备注（原名）');
    h.user.uid = 'other';
    expect(name(), '原名');
    ctx.tick();
    expect(name(), '原名（同事）');
    h.user.uid = '';
    ctx.tick();
    expect(name(), '原名');
  });
}
