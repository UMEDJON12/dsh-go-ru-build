import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/logical_conversation.dart';
import 'package:dsh_app/state/read_list_identity.dart';
import 'package:dsh_app/state/unified_chat_metadata.dart';
import 'package:dsh_app/ui/chat/agent/agent_logical_history.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Archive extends LogicalConversationStore {
  _Archive(this.group);
  final LogicalConversation group;
  @override
  Future<List<LogicalConversation>> build() async => [group];
}

void main() {
  setUp(() => SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty());
  const source = UnifiedChatKey(HostRef.local, null, 'same');
  const codex = UnifiedChatKey(HostRef.local, 'codex', 'same');
  const agy = UnifiedChatKey(HostRef.local, 'acp:agy', 'same');
  const back = UnifiedChatKey(HostRef.local, null, 'next-dsh');
  const owner = ReadListIdentity('current-owner');

  test('one durable chat across different backend IDs, restart and switch back', () async {
    ProviderContainer mount(ReadListIdentity identity) =>
        ProviderContainer(overrides: [logicalConversationIdentityProvider.overrideWithValue(identity)]);
    var container = mount(owner);
    Future<void> add(UnifiedChatKey a, UnifiedChatKey b, String text) async {
      await container.read(logicalConversationsProvider.future);
      await container
          .read(logicalConversationsProvider.notifier)
          .append(
            identity: owner,
            source: a,
            destination: b,
            cwd: '/my/project',
            title: 'Title',
            priorContext: 'last context',
            pinned: true,
            archive: [(byUser: true, text: text)],
          );
    }

    await add(source, codex, 'text 1');
    container.dispose();
    container = mount(owner);
    await add(codex, agy, 'text 2');
    await add(agy, back, 'text 3');
    final rows = await container.read(logicalConversationsProvider.future);
    expect(rows.single.parts, [source, codex, agy, back]);
    expect(rows.single.current, back);
    expect(rows.single.pinned, true);
    expect(rows.single.title, 'Title');
    expect(rows.single.cwd, '/my/project');
    await expectLater(add(source, codex, 'old'), throwsA(isA<UnifiedChatMetadataFailure>()));
    container.dispose();
    container = mount(const ReadListIdentity('another owner'));
    expect(await container.read(logicalConversationsProvider.future), isEmpty);
    container.dispose();
  });

  test('visible text is exact, internal thought and detected credentials never go in the draft', () {
    final l10n = lookupL10n(AppLocale.ru);
    final visible = visibleLogicalHistory([
      UserChatItem(seq: 1, time: DateTime(2026), text: 'Привет', images: [], files: []),
      const AssistantChatItem(id: 'a2', text: 'Готово', reasoning: 'internal chain'),
      const AssistantChatItem(id: 'a3', text: 'transient', reasoning: '', streaming: true),
    ]);
    expect(visible.map((entry) => entry.text), ['Привет', 'Готово']);
    final text = logicalHandoffContext(l10n, [...visible, (byUser: true, text: 'password=fictional-opaque-value\nпароль: test-ru-secret')]);
    expect(text, contains('Вы: Привет'));
    expect(text, contains('Агент: Готово'));
    expect(text, isNot(contains('fictional-opaque-value')));
    expect(text, isNot(contains('test-ru-secret')));
    final fields = logicalHandoffContext(l10n, [
      (byUser: true, text: '{"access_token":"example-access","visible":"keep", "Client_Secret":"example-client"}'),
      (byUser: false, text: 'refresh_token: example-refresh\naccess-token=example-hyphen\nAuthorization: Bearer example-auth'),
    ]);
    for (final fixture in ['example-access', 'example-client', 'example-refresh', 'example-hyphen', 'example-auth']) {
      expect(fields, isNot(contains(fixture)));
    }
    expect(fields, contains('"visible":"keep"'));
    expect(text, isNot(contains('internal chain')));
    expect(
      () => logicalHandoffContext(l10n, [(byUser: true, text: 'ы' * logicalHistoryMaxBytes)]),
      throwsFormatException,
    );
  });
  testWidgets('archive is a named action that exposes prior visible messages in order', (tester) async {
    final group = LogicalConversation(
      parts: [source, codex],
      cwd: '/my/project',
      title: 'Old',
      archive: [(byUser: true, text: 'first visible text'), (byUser: false, text: 'second visible text')],
      pinned: false,
      date: 1,
      priorContext: 'not rendered',
    );
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [logicalConversationsProvider.overrideWith(() => _Archive(group))],
        child: const MaterialApp(
          home: Scaffold(body: LogicalHistoryButton(part: codex)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final open = find.byTooltip(appL10n.logicalHistoryArchive);
    expect(open, findsOneWidget);
    await tester.tap(open);
    await tester.pumpAndSettle();
    final first = find.text('${appL10n.logicalHistoryUser}: first visible text');
    final last = find.text('${appL10n.logicalHistoryAgent}: second visible text');
    expect(first, findsOneWidget);
    expect(last, findsOneWidget);
    expect(tester.getTopLeft(first).dy, lessThan(tester.getTopLeft(last).dy));
    expect(find.text('not rendered'), findsNothing);
    semantics.dispose();
  });
}
