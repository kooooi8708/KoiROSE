import 'dart:async';

// Use the same Material library as the extension.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koirose_user_remarks/main.dart';
import 'package:koirose_user_remarks/remarks.dart';
import 'package:koirose_user_remarks/store.dart';
import 'package:rose_ext/rose_ext.dart';

void main() {
  testWidgets('user menu on all surfaces and profile edit preserve real name', (
    tester,
  ) async {
    final host = TestHost();
    final ctx = TestContext(host);
    createPlugin().activate(ctx);
    addTearDown(ctx.dispose);
    addTearDown(host.room.close);
    const user = RoseUser(uid: '123', name: '小花');
    final menu = ctx.middleware(Hooks.userMenu);
    final sections = ctx.middleware(Hooks.profileSections);
    final lookup = ctx.middleware(Hooks.userLook);
    for (final surface in UserSurface.values) {
      final items = menu(
        UserMenuContext(user: user, surface: surface),
        (c) => [],
      );
      expect(items.single.label, '设置备注');
    }
    final card = sections(user, (u) => []).single;
    await tester.pumpWidget(app(Builder(builder: card.build)));
    expect(find.text('原昵称  小花'), findsOneWidget);
    await tester.tap(find.text('设置备注'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '花花');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('花花'), findsOneWidget);
    expect(find.text('原昵称  小花'), findsOneWidget);
    expect(ctx.invalidations, contains('list.profileSections'));
    final edit = menu(
      const UserMenuContext(user: user, surface: UserSurface.memberList),
      (c) => [],
    ).single;
    expect(edit.label, '修改备注');
    final context = tester.element(find.text('花花'));
    unawaited(Future<void>.sync(() => edit.run(context)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '新备注');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(lookup(user, (u) => UserLook(name: u.name)).name, '新备注');
    await tester.tap(find.text('修改备注'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除备注'));
    await tester.pumpAndSettle();
    expect(find.text('设置备注'), findsOneWidget);
    expect(lookup(user, (u) => UserLook(name: u.name)).name, '小花');
  });

  test('backups retain exact UIDs and reject malformed or repeated rows', () {
    final first = UserRemark('001', '同学🌹', '同名');
    final second = UserRemark('1', '同事', '同名');
    final data = encodeRemarks(<String, UserRemark>{
      first.uid: first,
      second.uid: second,
    });
    final decoded = decodeRemarks(data);
    expect(decoded.keys, <String>['001', '1']);
    expect(decoded['001']?.remark, '同学🌹');
    expect(decoded['1']?.originalName, '同名');
    final row = '{"uid":"001","remark":"甲","originalName":"同名"}';
    expect(() => decodeRemarks(backup('[$row,$row]')), throwsFormatException);
    expect(() => decodeRemarks(backup(r'[{"uid":1}]')), throwsFormatException);
    expect(
      () => decodeRemarks(
        backup(r'[{"uid":"001","remark":"a\nb","originalName":""}]'),
      ),
      throwsFormatException,
    );
    expect(
      () => decodeRemarks(data.replaceFirst('"version":1', '"version":2')),
      throwsFormatException,
    );
    expect(() => decodeRemarks('[' * 2000001), throwsFormatException);
    expect(validUid(' 001'), isFalse);
  });

  test(
    'failed and concurrent writes preserve the last committed snapshot',
    () async {
      final storage = TestStorage();
      final store = RemarksStore(storage, 'me', () => 'me');
      final pending = Completer<void>();
      storage.pending = pending;
      final saving = write(store, '001', '甲');
      expect(store.find('001'), isNull);
      expect(await write(store, '002', '乙'), isNotNull);
      pending.completeError(StateError('write failed'));
      expect(await saving, isNotNull);
      expect(storage.values, isEmpty);
      expect(store.find('001'), isNull);
      storage.pending = null;
      expect(await write(store, '001', '甲'), isNull);
      final before = store.find('001');
      expect(await write(store, '001', '乙', previous: before), isNull);
      expect(await write(store, '001', '过期编辑', previous: before), isNotNull);
      expect(store.find('001')?.remark, '乙');
      final restarted = RemarksStore(storage, 'me', () => 'me');
      expect(restarted.find('001')?.remark, '乙');
      store.dispose();
      restarted.dispose();
    },
  );

  test(
    'unreadable local data survives and disabled state invalidates late writes',
    () async {
      final storage = TestStorage();
      storage.values['book:me'] = '{bad json';
      final damaged = RemarksStore(storage, 'me', () => 'me');
      expect(damaged.loadFailed, isTrue);
      expect(await write(damaged, '001', '甲'), isNotNull);
      expect(storage.values['book:me'], '{bad json');
      damaged.dispose();

      storage.values.clear();
      final pending = Completer<void>();
      storage.pending = pending;
      final store = RemarksStore(storage, 'me', () => 'me');
      var refreshes = 0;
      store.addListener(() => refreshes++);
      final saving = write(store, '001', '甲');
      store.dispose();
      expect(store.active, isFalse);
      pending.complete();
      expect(await saving, isNotNull);
      expect(store.find('001'), isNull);
      expect(refreshes, 1);
    },
  );

  testWidgets(
    'public and private messages use sender UID and keep original body state',
    (tester) async {
      final host = TestHost();
      host.user.users['001'] = const RoseUser(uid: '001', name: '当前原昵称');
      final ctx = TestContext(host);
      createPlugin().activate(ctx);
      addTearDown(ctx.dispose);
      addTearDown(host.room.close);

      const first = RoseMessageRef(
        id: 'one',
        target: MessageTarget.public,
        senderUid: '001',
        senderName: '同名',
      );
      const private = RoseMessageRef(
        id: 'two',
        target: MessageTarget.private,
        peerUid: '001',
        senderUid: '002',
        senderName: '同名',
      );
      final action = ctx.slots.value<MessageActionContribution>(
        Slots.messageActions,
      );
      expect(action.when!(first.redacted()), isTrue);
      expect(
        action.when!(
          const RoseMessageRef(
            id: 'system',
            target: MessageTarget.public,
            senderUid: '',
            senderName: '系统',
          ),
        ),
        isFalse,
      );
      expect(ctx.slots._values.containsKey(Slots.messageBody.name), isFalse);
      final look = ctx.middleware(Hooks.userLook);
      UserLook display(String uid) =>
          look(RoseUser(uid: uid, name: '同名'), (u) => UserLook(name: u.name));

      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Column(
              children: [
                const Text('宿主昵称'),
                const _Counter(),
                const Text('另一个发送者'),
                TextButton(
                  onPressed: () => action.run(
                    RoseCommandContext(context: context),
                    first.redacted(),
                  ),
                  child: const Text('消息菜单'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('点按 0'));
      await tester.pump();
      await tester.tap(find.text('消息菜单'));
      await tester.pumpAndSettle();
      expect(find.text('原昵称  当前原昵称'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '我的备注');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('我的备注'), findsNothing);
      expect(display(first.senderUid).name, '我的备注');
      expect(display(first.senderUid).isAlias, isTrue);
      expect(display(private.senderUid).name, '同名');
      expect(ctx.invalidations, contains('look.user'));
      expect(find.text('宿主昵称'), findsOneWidget);
      expect(find.text('点按 1'), findsOneWidget);
      expect(find.text('另一个发送者'), findsOneWidget);

      await tester.tap(find.text('消息菜单'));
      await tester.pumpAndSettle();
      expect(find.text('我的备注'), findsOneWidget);
      await tester.tap(find.text('删除备注'));
      await tester.pumpAndSettle();
      expect(find.text('我的备注'), findsNothing);
      expect(find.text('点按 1'), findsOneWidget);

      expect(display(first.senderUid).name, '同名');
      expect(display(first.senderUid).isAlias, isFalse);
      await tester.tap(find.text('消息菜单'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '需保留');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      ctx.dispose();
      await tester.pumpAndSettle();
      expect(find.text('需保留'), findsNothing);
      expect(find.text('点按 1'), findsOneWidget);
      final restarted = RemarksStore(host.storage, 'me', () => 'me');
      expect(restarted.find('001')?.remark, '需保留');
      restarted.dispose();
    },
  );

  testWidgets(
    'manager searches, imports, exports, refreshes room and cleans up open editor on disable',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 740);
      addTearDown(tester.view.reset);
      final host = TestHost();
      host.room.roster = <RoseUser>[const RoseUser(uid: '002', name: '房间甲')];
      final ctx = TestContext(host);
      createPlugin().activate(ctx);
      addTearDown(ctx.dispose);
      addTearDown(host.room.close);
      final settings = ctx.slots.value<SettingsPageContribution>(
        Slots.settingsPages,
      );
      final command = ctx.slots.value<RoseCommand>(Slots.paletteCommands);
      expect(command.id, 'remarks.manage');
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => settings.builder(context, isMobile: true),
          ),
          brightness: Brightness.dark,
        ),
      );
      await tester.tap(find.text('当前房间'));
      await tester.pumpAndSettle();
      expect(find.text('房间甲'), findsOneWidget);

      host.room.roster = <RoseUser>[const RoseUser(uid: '002', name: '房间乙')];
      host.room.enter();
      await tester.pumpAndSettle();
      expect(find.text('房间甲'), findsNothing);
      expect(find.text('房间乙'), findsOneWidget);

      await tester.tap(find.text('导入'));
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, 'bad data');
      await tester.tap(find.text('合并导入'));
      await tester.pumpAndSettle();
      expect(find.textContaining('无法导入'), findsOneWidget);
      await tester.enterText(
        field,
        backup(r'[{"uid":"002","remark":"旧好友","originalName":"旧昵称"}]'),
      );
      await tester.tap(find.text('合并导入'));
      await tester.pumpAndSettle();
      expect(find.text('已导入 1 条备注。'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      expect(find.text('旧好友'), findsOneWidget);
      expect(find.textContaining('原昵称  房间乙'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'no results');
      await tester.pumpAndSettle();
      expect(find.text('找不到匹配的用户'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '002');
      await tester.pumpAndSettle();
      expect(find.text('旧好友'), findsOneWidget);

      await tester.tap(find.text('导出'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制 JSON'));
      await tester.pumpAndSettle();
      expect(decodeRemarks(host.ui.copied!)['002']?.remark, '旧好友');
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('旧好友'));
      await tester.pumpAndSettle();
      expect(find.text('设置备注'), findsOneWidget);
      ctx.dispose();
      await tester.pumpAndSettle();
      expect(find.text('请登录后重新打开，或检查账号和扩展状态。'), findsWidgets);
      expect(find.text('保存'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('palette opens the manager with desktop panel constraints', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    final host = TestHost();
    final ctx = TestContext(host);
    createPlugin().activate(ctx);
    addTearDown(ctx.dispose);
    addTearDown(host.room.close);
    final command = ctx.slots.value<RoseCommand>(Slots.paletteCommands);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => command.run(RoseCommandContext(context: context)),
            child: const Text('从命令面板打开'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('从命令面板打开'));
    await tester.pumpAndSettle();
    expect(find.text('已保存'), findsOneWidget);
    expect(find.text('还没有用户备注'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

String backup(String rows) =>
    '{"format":"koirose-user-remarks","version":1,"remarks":$rows}';

Future<String?> write(
  RemarksStore store,
  String uid,
  String remark, {
  UserRemark? previous,
}) => store.change(
  uid: uid,
  remark: remark,
  originalName: '原昵称',
  previous: previous,
);

Widget app(Widget body, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: ThemeData(brightness: brightness, useMaterial3: true),
      home: Scaffold(body: body),
    );

class _Counter extends StatefulWidget {
  const _Counter();
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int count = 0;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() => count++),
    child: Text('点按 $count'),
  );
}

class TestStorage implements StorageHost {
  final values = <String, Object?>{};
  Completer<void>? pending;

  @override
  T? get<T>(String key) => values[key] as T?;

  @override
  Future<void> set(String key, Object? value) async {
    final gate = pending;
    if (gate != null) await gate.future;
    values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestRoom implements RoomHost {
  final _changes = StreamController<RoseRoom?>.broadcast();
  List<RoseUser> roster = <RoseUser>[];

  @override
  List<RoseUser> get members => roster;

  @override
  Stream<RoseRoom?> get changes => _changes.stream;
  void enter() => _changes.add(null);
  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestUser implements UserHost {
  String uid = 'me';
  @override
  RoseUser get self => RoseUser(uid: uid, name: '我');
  final users = <String, RoseUser>{};

  @override
  RoseUser? byUid(String uid) => users[uid];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestUi implements UiHost {
  String? copied;

  @override
  Future<void> copyText(String text) async => copied = text;

  @override
  Future<T?> showModal<T>(
    BuildContext context, {
    required String title,
    required WidgetBuilder builder,
    double maxDialogWidth = 560,
  }) => showDialog<T>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: maxDialogWidth,
        child: Builder(builder: builder),
      ),
    ),
  );

  @override
  Future<T?> showPanel<T>(
    BuildContext context, {
    required String title,
    required WidgetBuilder builder,
  }) => showDialog<T>(
    context: context,
    builder: (context) => Dialog(
      child: SizedBox(
        width: 1000,
        height: 680,
        child: Builder(builder: builder),
      ),
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestI18n implements I18nHost {
  final controller = StreamController<String>.broadcast(sync: true);
  @override
  String localeCode = 'zh_CN';
  @override
  Stream<String> get changes => controller.stream;
  void change(String code) {
    localeCode = code;
    controller.add(code);
  }

  @override
  String tr(String key, [Map<String, String>? params]) => key;
}

class TestHost implements RoseHost {
  @override
  final TestI18n i18n = TestI18n();
  @override
  final TestStorage storage = TestStorage();
  @override
  final TestRoom room = TestRoom();
  @override
  final TestUser user = TestUser();
  @override
  final TestUi ui = TestUi();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestSlots implements RoseSlots {
  TestSlots(this.bag);
  final DisposableBag bag;
  final _values = <String, Object>{};

  @override
  Disposable add<T extends Object>(
    SlotKey<T> key,
    T contribution, {
    int order = 0,
  }) {
    final slotName = contribution is LocalePackContribution
        ? 'locales.${contribution.localeCode}'
        : key.name;
    if (_values.containsKey(slotName))
      throw StateError('Duplicate slot: ${slotName}');
    _values[slotName] = contribution;
    return bag.addCallback(() => _values.remove(slotName));
  }

  T value<T extends Object>(SlotKey<T> key) => _values[key.name] as T;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestPipelines implements RosePipelines {
  TestPipelines(this.bag);
  final DisposableBag bag;
  final _events = <String, RoseEvent? Function(RoseEvent)>{};

  @override
  Disposable event(
    List<String> types,
    RoseEvent? Function(RoseEvent) handler, {
    int order = 0,
  }) {
    for (final type in types) {
      _events[type] = handler;
    }
    return bag.addCallback(_events.clear);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestContext implements RoseContext {
  TestContext(this.host);
  late void Function() tick;
  @override
  Disposable every(Duration period, void Function() callback) {
    tick = callback;
    return Disposable.empty;
  }

  final _hooks = <String, Object>{};
  final invalidations = <String>[];
  @override
  Disposable hook<I, O>(
    Hook<I, O> hook,
    Middleware<I, O> handler, {
    int order = 0,
  }) {
    _hooks[hook.name] = handler;
    return _bag.addCallback(() => _hooks.remove(hook.name));
  }

  Middleware<I, O> middleware<I, O>(Hook<I, O> hook) =>
      _hooks[hook.name] as Middleware<I, O>;
  @override
  void invalidate(
    Hook<Object?, Object?> hook, [
    Iterable<Object> keys = const [],
  ]) {
    invalidations.add(hook.name);
  }

  final _bag = DisposableBag();
  @override
  final TestHost host;
  @override
  late final TestSlots slots = TestSlots(_bag);
  @override
  late final TestPipelines pipelines = TestPipelines(_bag);

  @override
  T own<T extends Disposable>(T resource) => _bag.add(resource);

  @override
  Disposable listen<T>(Stream<T> stream, void Function(T) onData) {
    final subscription = stream.listen(onData);
    return _bag.addCallback(() => unawaited(subscription.cancel()));
  }

  @override
  void log(String message, {RoseLogLevel level = RoseLogLevel.info}) {}

  void dispose() => _bag.dispose();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
