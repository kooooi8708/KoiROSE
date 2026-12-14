// The published rosex bindings export this Material library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:rose_ext/rose_ext.dart';

import 'remarks.dart';
import 'store.dart';
import 'views.dart';

RosePlugin createPlugin() => UserRemarksPlugin();

class UserRemarksPlugin implements RosePlugin {
  @override
  PluginManifest get manifest => const PluginManifest(
    id: 'community.user-remarks',
    name: '用户昵称备注',
    version: '1.2.0-beta.2',
    api: '^1.2.0',
  );

  @override
  void activate(RoseContext ctx) {
    final store = RemarksStore(ctx.host.storage);
    ctx.own(Disposable.from(() => store.dispose()));
    final roomUpdates = ValueNotifier<int>(0);
    ctx.own(Disposable.from(() => roomUpdates.dispose()));
    ctx.listen(ctx.host.room.changes, (RoseRoom? _) {
      roomUpdates.value = roomUpdates.value + 1;
    });
    ctx.pipelines.event(
      <String>[RoseEventTypes.roomUserJoined, RoseEventTypes.roomUserLeft],
      (RoseEvent event) {
        roomUpdates.value = roomUpdates.value + 1;
        return event;
      },
    );
    if (store.loadFailed) {
      ctx.log('本地备注读取失败，已保护原数据。', level: RoseLogLevel.warn);
    }

    ctx.slots.add(
      Slots.messageActions,
      MessageActionContribution(
        id: 'edit-sender',
        label: '设置备注',
        icon: RoseIcons.edit,
        when: (RoseMessageRef message) =>
            store.active && validUid(message.senderUid),
        run: (RoseCommandContext c, RoseMessageRef message) async {
          if (!store.active || !validUid(message.senderUid)) return;
          await showRemarkEditor(
            c.context,
            ctx.host,
            store,
            message.senderUid,
            message.senderName,
          );
        },
      ),
    );

    ctx.hook(Hooks.userLook, (RoseUser user, next) {
      final look = next(user);
      final row = store.find(user.uid);
      if (!store.active || row == null) return look;
      return look.copyWith(name: row.remark, isAlias: true);
    });

    ctx.hook(Hooks.userMenu, (UserMenuContext menu, next) {
      final items = next(menu);
      final user = menu.user;
      if (!store.active || !validUid(user.uid)) return items;
      return [
        ...items,
        MenuEntry(
          id: 'edit-remark',
          label: store.find(user.uid) == null ? '设置备注' : '修改备注',
          visual: RoseVisual.glyph(RoseIcons.edit),
          run: (BuildContext? context) async {
            if (context != null && store.active) {
              await showRemarkEditor(
                context,
                ctx.host,
                store,
                user.uid,
                user.name,
              );
            }
          },
        ),
      ];
    });

    ctx.hook(Hooks.profileSections, (RoseUser user, next) {
      final sections = next(user);
      if (!store.active || !validUid(user.uid)) return sections;
      return [
        ...sections,
        ProfileSection(
          id: 'local-remark',
          title: '本机备注',
          build: (BuildContext context) => ListenableBuilder(
            listenable: store,
            builder: (BuildContext inner, Widget? child) {
              if (!store.active) return const SizedBox.shrink();
              final row = store.find(user.uid);
              final original = user.name.isNotEmpty
                  ? user.name
                  : (row?.originalName ?? '');
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (row != null) Text(row.remark),
                    Text('原昵称  ${original.isEmpty ? "未知" : original}'),
                    TextButton(
                      onPressed: () => showRemarkEditor(
                        inner,
                        ctx.host,
                        store,
                        user.uid,
                        original,
                      ),
                      child: Text(row == null ? '设置备注' : '修改备注'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ];
    });

    // Every committed change, including bulk import and restore, can affect
    // cached looks for users outside the current room.
    store.addListener(() {
      if (!store.active) return;
      ctx.invalidate(Hooks.userLook);
      ctx.invalidate(Hooks.profileSections);
    });

    ctx.slots.add(
      Slots.paletteCommands,
      RoseCommand(
        id: 'remarks.manage',
        title: '管理用户备注',
        icon: RoseIcons.label,
        run: (RoseCommandContext c) async {
          if (!store.active) return;
          await ctx.host.ui.showPanel<void>(
            c.context,
            title: '管理用户备注',
            builder: (BuildContext context) => guardedRemarkView(
              store,
              RemarksPanel(
                host: ctx.host,
                store: store,
                roomUpdates: roomUpdates,
              ),
            ),
          );
        },
      ),
    );

    ctx.slots.add(
      Slots.settingsPages,
      SettingsPageContribution(
        id: 'manage',
        title: '用户昵称备注',
        icon: RoseIcons.label,
        builder: (BuildContext context, {required bool isMobile}) =>
            guardedRemarkView(
              store,
              RemarksPanel(
                host: ctx.host,
                store: store,
                roomUpdates: roomUpdates,
              ),
            ),
      ),
    );
  }
}
