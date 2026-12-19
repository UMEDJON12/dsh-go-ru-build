import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/remote/ssh/ssh_link.dart' show HostKeyPrompt;
import 'package:dsh_app/ui/common/capsule_chip.dart';
import 'package:dsh_app/ui/common/masked_text_controller.dart';
import 'package:dsh_app/ui/remote/agent_sign_in_page.dart' show AgentCodePill;
import 'package:dsh_app/ui/remote/host_key_dialog.dart' show confirmHostKey;
import 'package:dsh_app/ui/remote/link_progress.dart' show LinkProgressCard;
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/agent_host_state.dart';
import 'package:dsh_app/state/connection_state.dart' show localConnectionProvider;
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/model_channels_state.dart';
import 'package:dsh_app/ui/providers/provider_form_page.dart';
import 'package:dsh_app/ui/remote/agent_engine_bar.dart';
import 'package:dsh_app/ui/remote/agent_host_card.dart';
import 'package:dsh_app/ui/remote/agent_route_copy.dart';
import 'package:dsh_app/ui/remote/agent_safe_error.dart';
import 'package:dsh_app/ui/remote/agent_settings_page.dart';
import 'package:dsh_app/ui/remote/model_channel_page.dart';
import 'package:dsh_app/ui/remote/model_channels_page.dart';
import 'package:dsh_app/ui/remote/ssh_host_form.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart' show FakeConnection;

const _ru = Locale('ru');
final _l10n = lookupL10n(_ru);

Widget _app(Widget page, {List<Override> overrides = const []}) => ProviderScope(
  overrides: [localConnectionProvider.overrideWith(FakeConnection.new), ...overrides],
  child: MaterialApp(
    theme: buildLightTheme(),
    locale: _ru,
    supportedLocales: L10n.supportedLocales,
    localizationsDelegates: L10n.localizationsDelegates,
    home: page,
  ),
);

SemanticsNode _node(WidgetTester tester, Pattern label) {
  final finder = find.bySemanticsLabel(label);
  expect(finder, findsOneWidget, reason: 'one focus stop for $label');
  return tester.getSemantics(finder);
}

void _activate(SemanticsNode node) {
  expect(node.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
  node.owner!.performAction(node.id, ui.SemanticsAction.tap);
}

class _Host extends AgentHostController {
  _Host(super.host);
  bool? requested;

  @override
  AgentHostView build() => const AgentHostView(supported: true);

  @override
  Future<void> refresh() async {}

  @override
  Future<void> setOn(bool on) async {
    requested = on;
    state = state.copyWith(on: on, work: () => AgentHostWork.starting);
  }
}

void main() {
  test('localize built-in model labels without renaming user-defined endpoints or account identifiers', () {
    final original = channelPresets.singleWhere((entry) => entry.id == 'zhipu');
    final vendor = ModelChannel(id: 'unchanged', name: original.name, endpoints: original.endpoints);
    const custom = ModelChannel(id: 'custom', name: '智谱 GLM', endpoints: {'gemini': ''});
    final key = AgentApiKey(id: 'unchanged', name: original.name, baseUrl: original.endpoints['anthropic']);
    expect(_l10n.presetTitle(original.name), 'Zhipu GLM');
    expect(_l10n.channelTitle(vendor), 'Zhipu GLM');
    expect(_l10n.channelTitle(custom), custom.name);
    expect(_l10n.routeTitle(key), 'Zhipu GLM');
    expect(_l10n.agentListSeparator, ', ');
    expect(vendor.name, original.name);
    expect(vendor.id, 'unchanged');
    expect(key.name, original.name);
    expect(key.id, 'unchanged');
  });

  test('Agent error wording allows only known code and never a raw message, key, error code, or HTTP body', () {
    const fixture = 'Authorization: Bearer synthetic-token?code=synthetic-oauth';
    const busy = DshRemoteException('agent-backends/auth-busy', fixture, {'internal': fixture});
    expect(safeAgentErrorText(_l10n, busy), '${_l10n.agentLoginBusy} (auth-busy)');
    expect(safeAgentErrorText(_l10n, busy, includeCode: false), _l10n.agentLoginBusy);
    const unexpected = DshRemoteException('agent-backends/auth-busy/synthetic-secret', fixture, {'internal': fixture});
    expect(safeAgentDiagnosticCode(unexpected), isNull);
    expect(safeAgentErrorText(_l10n, unexpected), '${_l10n.commonFailedTryAgain} (UNKNOWN)');
    const http = DshHttpException(401, fixture, body: fixture);
    expect(safeAgentErrorText(_l10n, http), '${_l10n.agentLoginExpired} (HTTP 401)');
    expect(
      safeAgentErrorText(_l10n, const DshTransportException(fixture)),
      '${_l10n.remoteErrHostUnreachable} (TRANSPORT)',
    );
    expect(safeAgentDiagnosticCode('https://example.invalid/?key=synthetic'), isNull);
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Russian engine picker exposes selection and a separate settings action', (tester) async {
    const agents = [
      AgentBackendInfo(id: 'claude', label: 'Claude Code', acp: false, installed: true, auth: 'ok'),
      AgentBackendInfo(id: 'codex', label: 'Codex', acp: false, installed: true, auth: 'ok'),
      AgentBackendInfo(id: 'acp:agy', label: 'Antigravity', acp: true, installed: true, auth: 'missing'),
      AgentBackendInfo(id: 'acp:gemini', label: 'Gemini', acp: true, installed: true, auth: 'ok'),
    ];
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => showAgentEngineSheet(context), child: const Text('Выбрать')),
          ),
        ),
        overrides: [
          agentBackendsProvider.overrideWith((ref) async => const AgentBackendsSnapshot(backends: agents, live: [])),
        ],
      ),
    );
    final container = ProviderScope.containerOf(tester.element(find.text('Выбрать')));
    await tester.tap(find.text('Выбрать'));
    await tester.pumpAndSettle();

    final dsh = _node(tester, _l10n.agentBackendDsh);
    expect(dsh.getSemanticsData().flagsCollection.isSelected, ui.Tristate.isTrue);
    for (final agent in agents) {
      final node = _node(tester, agent.label);
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.flagsCollection.isSelected, ui.Tristate.isFalse);
      expect(data.value, isNotEmpty);
      final settings = _node(tester, '${_l10n.agentSettingsTitle}: ${agent.label}');
      expect(settings.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    }
    _activate(_node(tester, 'Codex'));
    await tester.pumpAndSettle();
    expect(container.read(agentBackendChoiceProvider), 'codex');
    expect(find.bySemanticsLabel('Codex'), findsNothing);

    await tester.tap(find.text('Выбрать'));
    await tester.pumpAndSettle();
    _activate(_node(tester, '${_l10n.agentSettingsTitle}: Gemini'));
    await tester.pumpAndSettle();
    expect(tester.widget<AgentSettingsPage>(find.byType(AgentSettingsPage)).backendId, 'acp:gemini');
    expect(container.read(agentBackendChoiceProvider), 'codex');
  });

  testWidgets('shared model channel reports single-route selection and multi-route switch state', (tester) async {
    const channel = ModelChannel(
      id: 'fixture',
      name: 'Тестовый канал',
      models: ['sample-model[1m]'],
      fits: {'claude', 'pi'},
      uses: {'claude', 'pi'},
    );
    const all = ModelChannels(
      channels: [channel],
      targets: [
        ModelChannelTarget(backend: 'claude', label: 'Claude Code', installed: true, account: 'ok'),
        ModelChannelTarget(backend: 'pi', label: 'Pi', installed: true, account: 'ok', many: true),
      ],
    );
    for (final backend in ['claude', 'pi']) {
      await tester.pumpWidget(
        _app(
          ModelChannelsPage(key: ValueKey(backend), backendId: backend),
          overrides: [modelChannelsProvider.overrideWith((ref) async => all)],
        ),
      );
      await tester.pumpAndSettle();
      final node = _node(tester, 'Тестовый канал, sample-model');
      final data = node.getSemanticsData();
      if (backend == 'claude') {
        expect(data.flagsCollection.isSelected, ui.Tristate.isTrue);
        expect(data.hasAction(ui.SemanticsAction.tap), isFalse);
      } else {
        expect(data.flagsCollection.isToggled, ui.Tristate.isTrue);
        expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
      }
    }
  });

  testWidgets('channel invariant: API key is editable by label, but masked in semantics', (tester) async {
    await tester.pumpWidget(_app(const ModelChannelPage(all: ModelChannels())));
    await tester.pumpAndSettle();
    final widget = find.byWidgetPredicate((w) => w is TextField && w.controller is MaskedTextController);
    expect(widget, findsOneWidget);
    await tester.ensureVisible(widget);
    await tester.pumpAndSettle();

    // InputDecorator can announce the hint before the caption. Identify the
    // native editing node by role and localized name, not string ordering.
    SemanticsNode field() {
      final nodes = tester.semantics.simulatedAccessibilityTraversal().where((node) {
        final data = node.getSemanticsData();
        return data.flagsCollection.isTextField && data.label.contains(_l10n.mediaSettingsApiKey);
      });
      expect(nodes, hasLength(1), reason: 'one native editing stop named API key');
      return nodes.single;
    }

    final editable = field();
    final reveal = _node(tester, '${_l10n.engineFieldShow}: ${_l10n.mediaSettingsApiKey}');
    expect(reveal.id, isNot(editable.id));
    expect(reveal.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(reveal.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    _activate(editable);
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('fixture-not-secret');
    await tester.pumpAndSettle();
    expect(field().getSemanticsData().value, '•' * 'fixture-not-secret'.length);
    expect(field().getSemanticsData().value, isNot(contains('fixture')));
  });

  testWidgets('Russian SSH labels are attached to native editable fields', (tester) async {
    await tester.pumpWidget(_app(const SshHostFormPage()));
    await tester.pumpAndSettle();
    expect(_l10n.remoteHost, matches(RegExp('[А-Яа-я]')));
    final field = _node(tester, RegExp(RegExp.escape(_l10n.remoteHost)));
    expect(field.getSemanticsData().flagsCollection.isTextField, isTrue);
    _activate(field);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.enterText('local-fixture.invalid');
    await tester.pumpAndSettle();
    expect(field.getSemanticsData().value, 'local-fixture.invalid');
  });

  testWidgets('merged model picker preserves saved choice and searchable text input', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: ModelPickerSheet(
            candidates: [for (var i = 0; i <= ModelPickerSheet.shortList; i++) DiscoveredModel(id: 'fixture-$i')],
            added: const {},
            picked: const {'fixture-0'},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_node(tester, 'fixture-0').getSemanticsData().flagsCollection.isChecked, ui.CheckedState.isTrue);
    expect(_node(tester, 'fixture-1').getSemanticsData().flagsCollection.isChecked, ui.CheckedState.isFalse);
    await tester.enterText(find.byType(TextField), 'fixture-1');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('fixture-0'), findsNothing);
    _activate(_node(tester, 'fixture-1'));
    await tester.pumpAndSettle();
    expect(_node(tester, 'fixture-1').getSemanticsData().flagsCollection.isChecked, ui.CheckedState.isTrue);
  });

  testWidgets('standalone SSH service toggle is one named switch and loses tap while busy', (tester) async {
    const host = HostRef.ssh('local-fixture');
    final controller = _Host(host);
    await tester.pumpWidget(
      _app(
        const Scaffold(body: AgentHostCard(host: host)),
        overrides: [agentHostProvider(host).overrideWith(() => controller)],
      ),
    );
    await tester.pumpAndSettle();
    expect(_l10n.agentHostUse, matches(RegExp('[А-Яа-я]')));
    final node = _node(tester, _l10n.agentHostUse);
    expect(node.getSemanticsData().flagsCollection.isToggled, ui.Tristate.isFalse);
    _activate(node);
    await tester.pumpAndSettle();
    expect(controller.requested, isTrue);
    final updated = _node(tester, _l10n.agentHostUse).getSemanticsData();
    expect(updated.flagsCollection.isToggled, ui.Tristate.isTrue);
    expect(updated.hasAction(ui.SemanticsAction.tap), isFalse);
    expect(updated.hint, _l10n.agentHostStarting);
  });
  testWidgets('SSH verification copies a single fingerprint without approving the trust dialog', (tester) async {
    const fingerprint = 'SHA256:syntheticFixture';
    String? clipboard;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    bool? trusted;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => trusted = await confirmHostKey(
                context,
                const HostKeyPrompt(
                  hostName: 'Тестовый хост',
                  address: 'fixture.invalid:22',
                  key: PresentedHostKey('ssh-ed25519', fingerprint),
                ),
              ),
              child: const Text('Открыть диалог'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть диалог'));
    await tester.pumpAndSettle();
    final copyLabel = '${_l10n.commonCopy}: ${_l10n.remoteHostFingerprint}';
    final copy = _node(tester, copyLabel);
    expect(copy.getSemanticsData().value, 'ED25519, $fingerprint');
    expect(copy.getSemanticsData().flagsCollection.isButton, isTrue);
    _activate(copy);
    await tester.pumpAndSettle();
    expect(clipboard, fingerprint);
    expect(trusted, isNull);
    final copied = _node(tester, copyLabel).getSemanticsData();
    expect(copied.flagsCollection.isLiveRegion, isTrue);
    expect(copied.hint, _l10n.commonCopied);
    await tester.tap(find.widgetWithText(TextButton, _l10n.commonCancel));
    await tester.pumpAndSettle();
    expect(trusted, isFalse);
  });

  testWidgets('SSH failure has localized live state and expands only by a named action', (tester) async {
    const message = 'Не удалось подключиться к тестовому хосту';
    const detail = 'fixture-detail';
    var retries = 0;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: LinkProgressCard(
            status: const HostLinkStatus(
              HostLinkPhase.failed,
              step: HostLinkStep.verifyHostKey,
              completed: {HostLinkStep.connect},
              error: HostLinkError(HostLinkErrorKind.hostKeyMismatch, message, detail: detail),
            ),
            onRetry: () => retries++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_node(tester, _l10n.remoteStepConnect).getSemanticsData().value, _l10n.commonDone);
    final failed = _node(tester, _l10n.remoteStepVerifyHostKey).getSemanticsData();
    expect(failed.value, _l10n.commonFailed);
    expect(failed.flagsCollection.isLiveRegion, isTrue);
    expect(_node(tester, message).getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    expect(find.text(detail), findsNothing);
    final show = _node(tester, _l10n.commonDetails);
    expect(show.getSemanticsData().flagsCollection.isExpanded, ui.Tristate.isFalse);
    _activate(show);
    await tester.pumpAndSettle();
    expect(find.text(detail), findsOneWidget);
    final hide = _node(tester, _l10n.commonCollapse);
    expect(hide.getSemanticsData().flagsCollection.isExpanded, ui.Tristate.isTrue);
    _activate(hide);
    await tester.pumpAndSettle();
    expect(find.text(detail), findsNothing);
    _activate(_node(tester, _l10n.commonRetry));
    expect(retries, 1);
  });

  testWidgets('sign-in code has one named copy control and confirms copied status', (tester) async {
    const code = 'ABCD-EFGH';
    var copies = 0;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return AgentCodePill(code: code, copied: copies != 0, onTap: () => setState(() => copies++));
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final copy = _node(tester, _l10n.engineSubscriptionCopyCode);
    expect(copy.getSemanticsData().value, code);
    expect(copy.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(find.bySemanticsLabel(code), findsNothing);
    _activate(copy);
    await tester.pumpAndSettle();
    expect(copies, 1);
    final copied = _node(tester, _l10n.engineSubscriptionCopyCode).getSemanticsData();
    expect(copied.flagsCollection.isLiveRegion, isTrue);
    expect(copied.hint, _l10n.commonCopied);
  });

  testWidgets('disabled model chip stays named and selected without a tap action', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: CapsuleChoiceChip(
            label: 'Тестовая модель',
            selected: true,
            enabled: false,
            onSelected: () => fail('disabled app callback must not run'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final chip = _node(tester, 'Тестовая модель').getSemanticsData();
    expect(chip.flagsCollection.isSelected, ui.Tristate.isTrue);
    expect(chip.flagsCollection.isEnabled, ui.Tristate.isFalse);
    expect(chip.hasAction(ui.SemanticsAction.tap), isFalse);
  });
  testWidgets('SSH private-key field is one editable stop and masks the synthetic key until revealed', (tester) async {
    const fixture = 'synthetic-private-key';
    await tester.pumpWidget(_app(const SshHostFormPage()));
    await tester.pumpAndSettle();
    final segment = find.text(_l10n.remotePrivateKey);
    await tester.ensureVisible(segment);
    await tester.pumpAndSettle();
    _activate(_node(tester, _l10n.remotePrivateKey));
    await tester.pumpAndSettle();
    final field = find.byWidgetPredicate((w) => w is TextField && w.controller is MaskedTextController);
    expect(field, findsOneWidget);
    await tester.ensureVisible(field);
    await tester.enterText(field, fixture);
    await tester.pumpAndSettle();
    final input = tester.getSemantics(field).getSemanticsData();
    expect(input.flagsCollection.isTextField, isTrue);
    expect(input.label, contains(_l10n.remotePrivateKey));
    expect(input.value, '•' * fixture.length);
    final reveal = find.byTooltip('${_l10n.remoteShow}: ${_l10n.remotePrivateKey}');
    expect(reveal, findsOneWidget);
    await tester.tap(reveal);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(field).getSemanticsData().value, fixture);
    expect(find.byTooltip('${_l10n.commonHide}: ${_l10n.remotePrivateKey}'), findsOneWidget);
  });
}
