// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/agent_settings_state.dart';
import 'package:dsh_app/ui/chat/agent/agent_cards.dart';
import 'package:dsh_app/ui/chat/agent/agent_commands.dart';
import 'package:dsh_app/ui/chat/agent/agent_images.dart';
import 'package:dsh_app/ui/chat/agent/agent_mode_sheet.dart';
import 'package:dsh_app/ui/chat/agent/agent_model_sheet.dart';
import 'package:dsh_app/ui/chat/agent_chat_screen.dart' show appendAgentHandoffText;
import 'package:dsh_app/ui/chat/media/media_viewer.dart';
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_widgets.dart' show DshUiConfirmButton;
import 'package:dsh_app/ui/chat/widgets/image_gallery.dart' show ZoomableImage;
import 'package:dsh_app/ui/chat/widgets/approval_card.dart';
import 'package:dsh_app/ui/chat/widgets/attachments.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reader_regression_test.dart' show activate, nodes;
import 'support/harness.dart';

class _ImageChat extends AgentChatController {
  @override
  AgentChatView build() => AgentChatView(
    backendId: 'acp:gemini',
    session: const AgentLiveSession(
      key: 'acp:gemini/fixture',
      backendId: 'acp:gemini',
      sessionId: 'fixture',
      cwd: '/fixture',
      status: 'idle',
    ),
  );
}

void main() {
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  test('known slash hints and modes use Russian; custom provider text stays verbatim', () {
    final view = AgentChatView(
      backendId: 'acp:gemini',
      capabilities: const AgentSessionCapabilities(
        commands: [
          AgentCommand(name: 'review', description: 'Review proposed changes'),
          AgentCommand(name: 'custom', description: 'Provider-specific action'),
        ],
      ),
    );
    final commands = agentSlashCommands(appL10n, view, agent: 'Gemini');
    expect(commands.singleWhere((c) => c.name == 'review').description, appL10n.agentCmdReviewHint);
    expect(commands.singleWhere((c) => c.name == 'custom').description, 'Provider-specific action');
    expect(agentModeLabel(appL10n, 'acp:gemini', 'plan', 'Plan'), appL10n.agentModePlan);
    expect(agentModeLabel(appL10n, 'acp:gemini', 'pro-custom', 'Other mode'), 'Other mode');
    expect(agentModeDescription(appL10n, 'acp:agy', 'plan', 'Read only'), appL10n.agentControlModePlan);
  });

  test('handoff rejects source/other host/existing chat and preserves existing destination draft', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final draft = (host: HostRef.local, backend: 'acp:gemini', text: 'Данные передачи', identity: Object());
    final notifier = container.read(agentDraftProvider.notifier)..put(draft);
    expect(agentDraftTargets(draft, host: HostRef.local, backend: 'acp:agy'), isFalse);
    expect(agentDraftTargets(draft, host: const HostRef.ssh('elsewhere'), backend: draft.backend), isFalse);
    expect(
      agentDraftTargets(draft, host: HostRef.local, backend: draft.backend, existingConversation: 'saved'),
      isFalse,
    );
    notifier.consume((host: HostRef.local, backend: draft.backend, text: draft.text, identity: Object()));
    expect(container.read(agentDraftProvider), draft);
    expect(agentDraftTargets(draft, host: HostRef.local, backend: draft.backend), isTrue);
    expect(appendAgentHandoffText('  Черновик  ', draft.text), '  Черновик  \n\nДанные передачи');
    notifier.consume(draft);
    expect(container.read(agentDraftProvider), isNull);
  });

  test('stable ACP send refusals remain actionable in Russian; unknown raw details are not spoken', () {
    expect(agentSubmitReason(appL10n, 'busy'), appL10n.agentBackendBusy);
    expect(agentSubmitReason(appL10n, 'disposed'), appL10n.agentSessionEnded);
    expect(agentSubmitReason(appL10n, 'cancelled'), appL10n.commonStopped);
    expect(agentSubmitReason(appL10n, 'provider raw message'), appL10n.commonFailedTryAgain);
  });

  test('known Codex instructions preserve the exact code and never rewrite unknown provider text', () {
    expect(
      localizeAgentAuthText(appL10n, 'Enter this device code on the verification page: ABC-123'),
      appL10n.agentAuthDeviceCodePrompt('ABC-123'),
    );
    expect(localizeAgentAuthText(appL10n, 'API key'), appL10n.agentControlAccountApiKey);
    expect(localizeAgentAuthText(appL10n, 'Enter the beta PIN'), 'Enter the beta PIN');
  });

  testWidgets('plan review presents Russian and sends the exact untranslated choice once', (tester) async {
    const wire = 'Yes, clear context and implement';
    final pending = Completer<void>();
    final answers = <List<QuestionAnswer>>[];
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: SingleChildScrollView(
            child: PlanReviewCard(
              request: const UserQuestionRequest(
                eventId: 'plan',
                sessionId: 'fixture',
                questions: [
                  UserQuestion(id: 'choice', question: 'Implement this plan?', intent: {'approve': wire}),
                ],
              ),
              onAnswer: (_, selection) {
                answers.add(selection);
                return pending.future;
              },
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    expect(find.text(appL10n.agentPlanReviewReady), findsOneWidget);
    expect(find.text(wire), findsNothing);
    final action = nodes(tester).singleWhere((n) => n.label == appL10n.agentPlanReviewApproveClearContext);
    activate(action);
    activate(action);
    await tester.pump();
    expect(answers.single.single.selected, [wire]);
    pending.complete();
    await tester.pump();
  });

  testWidgets('offline attachment key presents one real full-screen action to touch and accessibility', (tester) async {
    var opened = 0;
    await tester.pumpWidget(testApp(Scaffold(body: AttachButton(onPressed: null, onExpand: () => opened++))));
    await pumpFrames(tester);
    final actions = nodes(tester).where((n) => n.label.contains('поле ввода')).toList();
    expect(actions, hasLength(1));
    final action = actions.single;
    expect(action.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    expect(action.getSemanticsData().hasAction(ui.SemanticsAction.longPress), isFalse);
    activate(action);
    await tester.tap(find.byType(AttachButton));
    expect(opened, 2);
  });

  testWidgets('ACP model picker announces the actual read-only model without a fake action', (tester) async {
    await tester.pumpWidget(
      testApp(
        const Scaffold(body: Center(child: AgentModelChip())),
        overrides: [
          agentBackendsProvider.overrideWith((ref) async => null),
          agentChatControlsProvider.overrideWithValue((
            view: AgentChatView(
              backendId: 'acp:agy',
              capabilities: const AgentSessionCapabilities(model: 'provider/Gemini-Test'),
            ),
            unknown: false,
          )),
        ],
      ),
    );
    await pumpFrames(tester);
    final select = nodes(tester).singleWhere((n) => n.label == appL10n.viewModelLabel('Gemini-Test'));
    expect(select.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    activate(select);
    await pumpFrames(tester);
    expect(find.text(appL10n.agentModelOwn('Google Antigravity')), findsOneWidget);
    final current = nodes(tester).singleWhere((n) => n.label == 'Gemini-Test');
    expect(current.flagsCollection.isSelected, ui.Tristate.isTrue);
    expect(current.flagsCollection.isEnabled, ui.Tristate.isFalse);
    expect(current.getSemanticsData().hasAction(ui.SemanticsAction.tap), isFalse);
  });

  testWidgets('read-only ACP approval keeps exact command but exposes no pretend actions', (tester) async {
    const request = ApprovalRequest(
      eventId: 'approval',
      sessionId: 'fixture',
      toolName: 'Bash',
      raw: {
        'command': 'echo fixture',
        'options': [
          {'kind': 'allow-always', 'id': 'a'},
          {'kind': 'reject', 'id': 'r'},
        ],
      },
    );
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: ApprovalCard(request: request, onRespond: (_, _) async {}, interactive: false),
        ),
      ),
    );
    await pumpFrames(tester);
    expect(nodes(tester).any((n) => n.label.contains('echo fixture') || n.value.contains('echo fixture')), isTrue);
    expect(find.text(appL10n.chatAllowOnce), findsNothing);
    expect(find.text(appL10n.agentPermissionAlways), findsNothing);
    expect(find.text(appL10n.chatDecline), findsNothing);
  });

  testWidgets('ACP image nodes are labeled and tapping filename selects the right available image', (tester) async {
    await tester.pumpWidget(
      testApp(
        const Scaffold(
          body: AgentImageStrip(
            images: [
              AgentImage(id: 'missing', name: 'missing.png', width: 72, height: 132),
              AgentImage(id: 'wanted', name: 'wanted.png', width: 72, height: 132),
              AgentImage(id: 'other', name: 'other.png', width: 72, height: 132),
            ],
          ),
        ),
        overrides: [
          agentChatProvider.overrideWith(_ImageChat.new),
          agentImageProvider.overrideWith((ref, key) async => key.$2 == 'missing' ? null : tinyPng),
        ],
      ),
    );
    await pumpFrames(tester, 10);
    final missing = nodes(tester).singleWhere((n) => n.label.contains('missing.png'));
    expect(missing.value, appL10n.chatImageNotFound);
    expect(missing.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    final wanted = nodes(tester).singleWhere((n) => n.label.contains('wanted.png'));
    expect(wanted.label, contains(appL10n.mediaImageOf(2, 3)));
    activate(wanted);
    await pumpFrames(tester, 14);
    final viewer = tester.widget<MediaViewerPage>(find.byType(MediaViewerPage));
    expect(viewer.pictures?[viewer.initial].name, 'wanted.png');
  });
  testWidgets('busy structured confirmation retains its name without an actionable spinner', (tester) async {
    Widget screen({required bool busy}) => testApp(
      Scaffold(
        body: DshUiConfirmButton(
          label: 'Подтвердить проверку',
          primary: true,
          chosen: false,
          settled: false,
          busy: busy,
          enabled: !busy,
          onTap: () {},
        ),
      ),
    );
    await tester.pumpWidget(screen(busy: false));
    await pumpFrames(tester);
    final idle = nodes(tester).singleWhere((n) => n.label == 'Подтвердить проверку');
    expect(idle.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    await tester.pumpWidget(screen(busy: true));
    await tester.pump();
    final busy = nodes(tester).singleWhere((n) => n.label == 'Подтвердить проверку');
    expect(busy.id, idle.id);
    expect(busy.value, appL10n.chatSending);
    expect(busy.getSemanticsData().hasAction(ui.SemanticsAction.tap), isFalse);
  });

  testWidgets('gallery zoom is a reversible localized reader action without a pointer event', (tester) async {
    final zooms = <bool>[];
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: SizedBox.square(
            dimension: 140,
            child: ZoomableImage(
              semanticLabel: 'Пробное изображение',
              onZoomChanged: zooms.add,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    );
    final node = nodes(tester).singleWhere((n) => n.label == 'Пробное изображение');
    final zoom = CustomSemanticsAction.getIdentifier(CustomSemanticsAction(label: appL10n.stargazerInspectZoom));
    expect(node.getSemanticsData().customSemanticsActionIds, contains(zoom));
    node.owner!.performAction(node.id, ui.SemanticsAction.customAction, zoom);
    await tester.pump();
    final collapse = CustomSemanticsAction.getIdentifier(CustomSemanticsAction(label: appL10n.commonCollapse));
    expect(node.getSemanticsData().customSemanticsActionIds, contains(collapse));
    node.owner!.performAction(node.id, ui.SemanticsAction.customAction, collapse);
    expect(zooms, [true, false]);
  });
}
