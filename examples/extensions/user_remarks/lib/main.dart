import 'locales.dart';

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
    id: 'koi.remark',
    name: '用户备注',
    version: '1.2.1',
    api: '^1.2.0',
  );

  @override
  void activate(RoseContext ctx) {
    String account() {
      try {
        return ctx.host.user.self?.uid ?? '';
      } catch (_) {
        return '';
      }
    }

    void refresh() {
      ctx.invalidate(Hooks.userLook);
      ctx.invalidate(Hooks.profileSections);
    }

    RemarksStore openBook() {
      final book = RemarksStore(ctx.host.storage, account(), account);
      book.addListener(() {
        if (book.active) refresh();
      });
      return book;
    }

    var store = openBook();
    ctx.every(const Duration(seconds: 1), () {
      if (account() == store.owner) return;
      final previous = store;
      store = openBook();
      previous.dispose();
      refresh();
    });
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
      ctx.log(remarkText('readFailed'), level: RoseLogLevel.warn);
    }

    ctx.hook(Hooks.userLook, (RoseUser user, next) {
      final look = next(user);
      final row = store.find(user.uid);
      if (!store.active || row == null) return look;
      return look.copyWith(
        name: aliasFor(user.name, row.remark, store.mode),
        isAlias: true,
      );
    });

    ctx.hook(Hooks.userMenu, (UserMenuContext menu, next) {
      final items = next(menu);
      final user = menu.user;
      if (!store.active || !validUid(user.uid)) return items;
      return [
        ...items,
        MenuEntry(
          id: 'edit-remark',
          label: store.find(user.uid) == null
              ? remarkText('edit')
              : remarkText('modify'),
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
          title: remarkText('local'),
          build: (BuildContext context) => ListenableBuilder(
            listenable: store,
            builder: (BuildContext inner, Widget? child) {
              if (!store.active) return const SizedBox.shrink();
              final row = store.find(user.uid);
              final original = user.name.isNotEmpty
                  ? user.name
                  : (row?.originalName ?? '');
              final unknownName = remarkText('unknown');
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (row != null) Text(row.remark),
                    Text(
                      remarkText('nickname', [
                        '${original.isEmpty ? unknownName : original}',
                      ]),
                    ),
                    TextButton(
                      onPressed: () => showRemarkEditor(
                        inner,
                        ctx.host,
                        store,
                        user.uid,
                        original,
                      ),
                      child: Text(
                        row == null ? remarkText('edit') : remarkText('modify'),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ];
    });

    for (final code in ['zh_CN', 'zh_TW', 'en_US']) {
      ctx.slots.add(
        Slots.locales,
        LocalePackContribution(localeCode: code, strings: remarkPacks[code]!),
      );
    }
    final labels = <Disposable>[];
    void registerLabels(String code) {
      remarkLocale = code;
      for (final label in labels) {
        label.dispose();
      }
      labels.clear();
      labels.add(
        ctx.slots.add(
          Slots.messageActions,
          MessageActionContribution(
            id: 'edit-sender',
            label: remarkText('edit'),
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
        ),
      );

      labels.add(
        ctx.slots.add(
          Slots.paletteCommands,
          RoseCommand(
            id: 'remarks.manage',
            title: remarkText('manage'),
            icon: RoseIcons.label,
            run: (RoseCommandContext c) async {
              if (!store.active) return;
              await ctx.host.ui.showPanel<void>(
                c.context,
                title: remarkText('manage'),
                builder: (BuildContext context) => guardedRemarkView(
                  store,
                  () => RemarksPanel(
                    host: ctx.host,
                    store: store,
                    roomUpdates: roomUpdates,
                  ),
                ),
              );
            },
          ),
        ),
      );

      labels.add(
        ctx.slots.add(
          Slots.settingsPages,
          SettingsPageContribution(
            id: 'manage',
            title: remarkText('title'),
            icon: RoseIcons.label,
            builder: (BuildContext context, {required bool isMobile}) =>
                guardedRemarkView(
                  store,
                  () => RemarksPanel(
                    host: ctx.host,
                    store: store,
                    roomUpdates: roomUpdates,
                  ),
                ),
          ),
        ),
      );
    }

    registerLabels(ctx.host.i18n.localeCode);
    ctx.listen(ctx.host.i18n.changes, (String code) {
      registerLabels(code);
      store.refreshLabels();
      ctx.invalidate(Hooks.userMenu);
      ctx.invalidate(Hooks.profileSections);
    });
    ctx.own(
      Disposable.from(() {
        remarkLocale = 'zh_CN';
      }),
    );
  }
}
