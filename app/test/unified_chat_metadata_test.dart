import 'dart:async';

import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/read_list_identity.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/state/unified_chat_metadata.dart';
import 'package:dsh_app/state/workspaces_state.dart';
import 'package:dsh_client/dsh_client.dart' show RpcResult;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'shell/golden_harness.dart' show FakeRuntime, FakeSettings;
import 'workspace/support.dart' show FakeWorkspaceHost, workspaceHost;

class _Connections extends Notifier<AsyncValue<HostConnection?>> {
  _Connections(this._initial);
  final HostConnection? _initial;
  @override
  AsyncValue<HostConnection?> build() => AsyncData(_initial);
  void set(HostConnection? next) => state = AsyncData(next);
}

final _connections =
    NotifierProvider<_Connections, AsyncValue<HostConnection?>>(
      () => _Connections(null),
    );

class _SlowWorkspaceHost extends FakeWorkspaceHost {
  final pinReply = Completer<void>();

  @override
  Future<RpcResult> call(
    String endpoint,
    Map<String, Object?> args, {
    Duration? timeout,
  }) async {
    if (endpoint == 'workspace/pinSession') await pinReply.future;
    return super.call(endpoint, args, timeout: timeout);
  }
}

final class _Preferences extends InMemorySharedPreferencesAsync {
  _Preferences() : super.empty();
  bool fail = false;
  bool reject = false;
  int writes = 0;
  Completer<void>? blockWrite;

  @override
  Future<bool> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) async {
    writes++;
    final gate = blockWrite;
    if (gate != null) await gate.future;
    if (fail) throw StateError('private platform data');
    if (reject) return false;
    return super.setString(key, value, options);
  }
}

void main() {
  const dsh = UnifiedChatKey(HostRef.local, null, 'same/session');
  const codex = UnifiedChatKey(HostRef.local, 'codex', 'same/session');
  const acp = UnifiedChatKey(HostRef.local, 'acp:agy', 'same/session');
  const ssh = UnifiedChatKey(HostRef.ssh('other/host'), null, 'same/session');
  const relay = UnifiedChatKey(
    HostRef.relay('other/host', name: 'display label'),
    null,
    'same/session',
  );
  const relayRenamed = UnifiedChatKey(
    HostRef.relay('other/host', name: 'different label'),
    null,
    'same/session',
  );
  const computer = UnifiedChatKey(
    HostRef.computer('other/host'),
    'codex',
    'same/session',
  );
  const otherComputer = UnifiedChatKey(
    HostRef.computer('second-device'),
    'codex',
    'same/session',
  );
  final now = DateTime.utc(2026, 12, 17);
  late SharedPreferencesAsyncPlatform? previous;
  late _Preferences store;

  ProviderContainer open() => ProviderContainer(
    overrides: [unifiedChatMetadataClockProvider.overrideWithValue(() => now)],
  );

  setUp(() {
    previous = SharedPreferencesAsyncPlatform.instance;
    store = _Preferences();
    SharedPreferencesAsyncPlatform.instance = store;
  });
  tearDown(() => SharedPreferencesAsyncPlatform.instance = previous);

  test('2.1.2-ru.4 v1 metadata survives upgrade and reopening', () async {
    const fixture = '[{"hostKind":"local","hostId":"local","engine":"codex","sessionId":"s",'
        '"customTitle":"Проект","isPinned":true,"pinnedAt":1797700000000}]';
    await SharedPreferencesAsync().setString('unified_chat_metadata.v1', fixture);
    for (var i = 0; i < 2; i++) {
      final container = open();
      final rows = await container.read(unifiedChatMetadataProvider.future);
      final row = rows[UnifiedChatKey(HostRef.local, 'codex', 's')]!;
      expect(row.titleFor('auto'), 'Проект');
      expect(row.isPinned, isTrue);
      expect(row.pinnedAt?.millisecondsSinceEpoch, 1797700000000);
      container.dispose();
    }
  });

  test('isolates engines, host kinds and host IDs, and persists across provider restart', () async {
    final first = open();
    final controls = first.read(unifiedChatMetadataProvider.notifier);
    await Future.wait([
      controls.rename(dsh, '  Чат DSH  '),
      controls.rename(codex, 'Codex'),
      controls.rename(acp, 'Antigravity'),
      controls.rename(ssh, 'SSH'),
      controls.rename(relay, 'Relay'),
      controls.rename(computer, 'ПК'),
      controls.setPinned(computer, true),
      controls.setPinned(codex, true),
      controls.setPinned(relay, true),
    ]);
    first.dispose();

    final restarted = open();
    addTearDown(restarted.dispose);
    final rows = await restarted.read(unifiedChatMetadataProvider.future);
    expect(rows.length, 6);
    expect(rows[dsh]?.customTitle, 'Чат DSH');
    expect(rows[codex]?.customTitle, 'Codex');
    expect(rows[acp]?.customTitle, 'Antigravity');
    expect(rows[ssh]?.customTitle, 'SSH');
    expect(rows[relayRenamed]?.customTitle, 'Relay');
    expect(rows[codex]?.pinnedAt, now);
    expect(rows[relay]?.isPinned, isTrue);
    expect(rows[ssh]?.isPinnedOverride, isNull);
    expect(rows[computer]?.customTitle, 'ПК');
    expect(rows[computer]?.isPinned, isTrue);
    expect(rows[otherComputer], isNull);
  });

  test('ru.1/ru.2 host pins keep order; names import incrementally without replacing local edits', () async {
    final first = open();
    final before = first.read(unifiedChatMetadataProvider.notifier);
    await before.setPinned(acp, true);
    await before.rename(dsh, 'Личное имя');
    await before.importDsh(
      HostRef.local,
      titles: const {},
      pinnedSessionIds: const ['same/session', 'second', 'second'],
    );
    const second = UnifiedChatKey(HostRef.local, null, 'second');
    var rows = await first.read(unifiedChatMetadataProvider.future);
    expect(rows[dsh]?.isPinned, isTrue);
    expect(rows[dsh]!.pinnedAt!.isAfter(rows[second]!.pinnedAt!), isTrue);
    expect(rows[acp]!.pinnedAt!.isAfter(rows[dsh]!.pinnedAt!), isTrue);
    await before.setPinnedBatch([dsh, second], false);
    await before.importDsh(
      HostRef.local,
      titles: const {'same/session': 'Старое имя', 'second': 'Прежнее имя'},
      pinnedSessionIds: const ['same/session', 'second'],
    );
    first.dispose();

    final restarted = open();
    addTearDown(restarted.dispose);
    final again = restarted.read(unifiedChatMetadataProvider.notifier);
    final writes = store.writes;
    await again.importDsh(
      HostRef.local,
      titles: const {'same/session': 'Другое имя', 'second': 'Другое имя'},
      pinnedSessionIds: const ['second', 'same/session'],
    );
    rows = await restarted.read(unifiedChatMetadataProvider.future);
    expect(store.writes, writes);
    expect(rows[dsh]?.titleFor('Название с хоста'), 'Личное имя');
    expect(rows[dsh]?.isPinnedOverride, isFalse);
    expect(rows[dsh]?.pinnedAt, isNull);
    expect(rows[second]?.titleFor(null), 'Прежнее имя');
    expect(rows[second]?.titleFor('Более свежее'), 'Более свежее');
    expect(rows[second]?.isPinnedOverride, isFalse);
    expect(rows[codex], isNull);
  });

  test('an explicitly saved pin gets a live timestamp even if its native confirmation was imported first', () async {
    final c = open();
    addTearDown(c.dispose);
    final controls = c.read(unifiedChatMetadataProvider.notifier);
    await controls.importDsh(
      HostRef.local,
      titles: const {},
      pinnedSessionIds: const ['same/session'],
    );
    await controls.setPinned(dsh, true);
    await controls.setPinned(codex, true);
    final rows = await c.read(unifiedChatMetadataProvider.future);
    expect(rows[dsh]?.pinnedAt, now);
    expect(rows[codex]?.pinnedAt, now.add(const Duration(milliseconds: 1)));
    final before = store.writes;
    await controls.setPinned(dsh, true);
    expect(store.writes, before);
  });

  test(
    'rejected read/write leaves displayed and persisted metadata unchanged',
    () async {
      final container = open();
      addTearDown(container.dispose);
      final controls = container.read(unifiedChatMetadataProvider.notifier);
      await controls.rename(acp, 'До сбоя');
      store.fail = true;
      await expectLater(
        controls.rename(acp, 'Не сохранено'),
        throwsA(
          isA<UnifiedChatMetadataFailure>().having(
            (e) => e.toString(),
            'public error',
            'unified-chat-metadata/storage',
          ),
        ),
      );
      expect(
        container.read(unifiedChatMetadataProvider).value?[acp]?.customTitle,
        'До сбоя',
      );
      store.fail = false;
      store.reject = true;
      await expectLater(
        controls.setPinned(acp, true),
        throwsA(isA<UnifiedChatMetadataFailure>()),
      );
      expect(
        container.read(unifiedChatMetadataProvider).value?[acp]?.isPinned,
        isFalse,
      );
      store.reject = false;
      await controls.setPinned(acp, true);
      expect(
        container.read(unifiedChatMetadataProvider).value?[acp]?.customTitle,
        'До сбоя',
      );
      expect(
        container.read(unifiedChatMetadataProvider).value?[acp]?.isPinned,
        isTrue,
      );
    },
  );

  test('handoff copies title, copies pins only when requested, and leaves prior destination edits intact', () async {
    final container = open();
    addTearDown(container.dispose);
    final controls = container.read(unifiedChatMetadataProvider.notifier);
    await controls.rename(dsh, 'Главное обсуждение');
    await controls.setPinned(dsh, true);
    await controls.copyForHandoff(
      dsh,
      acp,
      fallbackTitle: 'Имя с хоста',
      includePin: false,
    );
    var rows = await container.read(unifiedChatMetadataProvider.future);
    expect(rows[acp]?.customTitle, 'Главное обсуждение');
    expect(rows[acp]?.isPinned, isFalse);
    await controls.copyForHandoff(
      dsh,
      codex,
      fallbackTitle: 'Имя с хоста',
      includePin: true,
    );
    rows = await container.read(unifiedChatMetadataProvider.future);
    expect(rows[codex]?.isPinned, isTrue);
    await controls.rename(acp, 'Другое личное имя');
    await controls.setPinned(acp, false);
    await controls.copyForHandoff(
      dsh,
      acp,
      fallbackTitle: 'Имя с хоста',
      includePin: true,
    );
    await controls.copyForHandoff(
      dsh,
      ssh,
      fallbackTitle: 'Имя с хоста',
      includePin: true,
    );
    rows = await container.read(unifiedChatMetadataProvider.future);
    expect(rows[acp]?.customTitle, 'Другое личное имя');
    expect(rows[acp]?.isPinned, isFalse);
    expect(rows[dsh]?.isPinned, isTrue);
    expect(rows[ssh], isNull);
  });

  test(
    'in-flight action commits before a recreated controller reads storage',
    () async {
      final first = open();
      final controls = first.read(unifiedChatMetadataProvider.notifier);
      await first.read(unifiedChatMetadataProvider.future);
      final gate = store.blockWrite = Completer<void>();
      final action = controls.rename(codex, 'Переименование');
      first.dispose();
      final second = open();
      addTearDown(second.dispose);
      final loading = second.read(unifiedChatMetadataProvider.future);
      gate.complete();
      await action;
      expect((await loading)[codex]?.customTitle, 'Переименование');
    },
  );

  test('live legacy baseline never follows an old connection into another host or an offline restart', () async {
    SharedPreferences.setMockInitialValues({});
    const switchedKey = UnifiedChatKey(HostRef.ssh('pc'), null, 'same/session');
    const lateKey = UnifiedChatKey(HostRef.ssh('pc'), null, 'only-old');
    const archivedKey = UnifiedChatKey(HostRef.local, null, 'archived');
    final phone = _SlowWorkspaceHost()
      ..seedSession('same/session', 'Название с телефона', now)
      ..seedSession('archived', 'Архивное название', now)
      ..archived = ['archived']
      ..pinned = ['same/session'];
    final pc = FakeWorkspaceHost()
      ..seedSession('same/session', 'Название с компьютера', now);
    final local = workspaceHost(phone);
    final remote = workspaceHost(pc, local: false);
    addTearDown(local.client.close);
    addTearDown(remote.client.close);

    final c = ProviderContainer(
      overrides: [
        _connections.overrideWith(() => _Connections(local)),
        activeConnectionProvider.overrideWith((ref) => ref.watch(_connections)),
        readListIdentityProvider.overrideWith(
          (ref) =>
              ReadListIdentity.of([ref.watch(activeHostProvider).encode()]),
        ),
        settingsProvider.overrideWith(
          () => FakeSettings(const AppSettings(loaded: true)),
        ),
        localRuntimeProvider.overrideWith(
          () => FakeRuntime(const LocalRuntimeState(loaded: true)),
        ),
      ],
    );
    final migration = c.listen(
      unifiedChatLegacyDshMigrationProvider,
      (_, _) {},
    );
    Future<Map<UnifiedChatKey, UnifiedChatMetadata>> settle() async {
      for (var i = 0; i < 12; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      await c.read(unifiedChatLegacyDshMigrationProvider.future);
      return c.read(unifiedChatMetadataProvider.future);
    }

    var rows = await settle();
    expect(rows[dsh]?.isPinned, isTrue);
    expect(rows[dsh]?.titleFor(null), 'Название с телефона');
    expect(rows[archivedKey]?.titleFor(null), 'Архивное название');

    final oldWrite = c.read(workspacesProvider.notifier).pinSession('only-old');
    c.read(activeHostProvider.notifier).select(switchedKey.host);
    // The selected Host changed before its connection did. A late frame from
    // the phone may not become a baseline for the computer.
    phone.push({
      'type': 'pinned',
      'pinnedSessionIds': ['same/session', 'only-old'],
    });
    rows = await settle();
    expect(rows[switchedKey], isNull);
    expect(rows[lateKey], isNull);

    c.read(_connections.notifier).set(remote);
    rows = await settle();
    expect(rows[switchedKey]?.titleFor(null), 'Название с компьютера');
    expect(rows[switchedKey]?.isPinned, isFalse);
    phone.pinReply.complete();
    await oldWrite;
    rows = await settle();
    expect(c.read(workspacesProvider).pinnedSessionIds, isEmpty);
    expect(rows[lateKey], isNull);
    await c
        .read(unifiedChatMetadataProvider.notifier)
        .rename(switchedKey, 'Моё имя');
    await c
        .read(unifiedChatMetadataProvider.notifier)
        .setPinned(switchedKey, false);
    migration.close();
    c.dispose();

    final restarted = ProviderContainer(
      overrides: [
        activeConnectionProvider.overrideWithValue(const AsyncData(null)),
      ],
    );
    addTearDown(restarted.dispose);
    final offlineMigration = restarted.listen(
      unifiedChatLegacyDshMigrationProvider,
      (_, _) {},
    );
    addTearDown(offlineMigration.close);
    await restarted.read(unifiedChatLegacyDshMigrationProvider.future);
    rows = await restarted.read(unifiedChatMetadataProvider.future);
    expect(rows[dsh]?.isPinned, isTrue);
    expect(rows[switchedKey]?.titleFor(null), 'Моё имя');
    expect(rows[switchedKey]?.isPinnedOverride, isFalse);
  });

  test(
    'damaged stored data is preserved instead of silently clearing all chats',
    () async {
      const bad =
          '[{"hostKind":"new-engine-host","hostId":"other", "sessionId":"id"}]';
      await store.setString(
        UnifiedChatMetadataController.preferenceKey,
        bad,
        const SharedPreferencesOptions(),
      );
      final container = open();
      addTearDown(container.dispose);
      await expectLater(
        container.read(unifiedChatMetadataProvider.future),
        throwsA(isA<UnifiedChatMetadataFailure>()),
      );
      await expectLater(
        container
            .read(unifiedChatMetadataProvider.notifier)
            .rename(dsh, 'Не затереть'),
        throwsA(isA<UnifiedChatMetadataFailure>()),
      );
      expect(
        await store.getString(
          UnifiedChatMetadataController.preferenceKey,
          const SharedPreferencesOptions(),
        ),
        bad,
      );
    },
  );
}
