import 'dart:ui' as ui;

import 'package:dsh_app/desktop/platform.dart';
import 'package:dsh_app/l10n/gen/app_localizations.dart';
import 'package:dsh_app/ui/hive/hive_bits.dart';
import 'package:dsh_app/ui/hive/hive_how.dart';
import 'package:dsh_app/ui/hive/hive_recipient.dart';
import 'package:dsh_app/ui/hive/hive_timeline.dart';
import 'package:dsh_app/ui/hive/second_look_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:dsh_app/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _surface(Widget child) => MaterialApp(
  locale: const Locale('ru'),
  localizationsDelegates: L10n.localizationsDelegates,
  supportedLocales: L10n.supportedLocales,
  theme: buildDarkTheme(),
  home: Scaffold(body: child),
);

void main() {
  setUp(() => debugDesktop = false);
  tearDown(() => debugDesktop = null);

  testWidgets('room collaboration options are named, actionable, and selected', (tester) async {
    var selectedEach = false;
    await tester.pumpWidget(
      _surface(
        StatefulBuilder(
          builder: (context, setState) => Row(
            children: [
              for (final each in [false, true])
                Expanded(
                  child: HiveHow(
                    each: each,
                    on: selectedEach == each,
                    onTap: () => setState(() => selectedEach = each),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    final l10n = L10n.of(tester.element(find.byType(HiveHow).first));
    final first = find.bySemanticsLabel(l10n.hiveHowSplit);
    final each = find.bySemanticsLabel(l10n.hiveHowEach);
    expect(first, findsOneWidget);
    expect(each, findsOneWidget);
    expect(tester.getSemantics(each).getSemanticsData().hasFlag(ui.SemanticsFlag.isButton), isTrue);
    expect(tester.getSemantics(each).getSemanticsData().hasFlag(ui.SemanticsFlag.isSelected), isFalse);
    expect(tester.getSemantics(first).getSemanticsData().hasFlag(ui.SemanticsFlag.isButton), isTrue);
    expect(tester.getSemantics(first).getSemanticsData().hasFlag(ui.SemanticsFlag.isSelected), isTrue);
    expect(tester.getSemantics(each).getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    tester.semantics.tap(find.semantics.byLabel(l10n.hiveHowEach));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(first).getSemanticsData().hasFlag(ui.SemanticsFlag.isSelected), isFalse);
    expect(tester.getSemantics(each).getSemanticsData().hasFlag(ui.SemanticsFlag.isSelected), isTrue);
  });

  testWidgets('timeline has accessibility seek actions without a drag gesture', (tester) async {
    double? sought;
    var releases = 0;
    await tester.pumpWidget(
      _surface(
        HiveTimeline(
          times: const [900000],
          now: 1800000,
          head: 900000,
          span: 1800000,
          onSeek: (part) => sought = part,
          onRelease: () => releases++,
          onLive: () {},
        ),
      ),
    );
    final l10n = L10n.of(tester.element(find.byType(HiveTimeline)));
    final slider = find.semantics.byPredicate(
      (node) => node.label == l10n.hiveLastHour && node.getSemanticsData().flagsCollection.isSlider,
    );
    tester.semantics.performAction(slider, ui.SemanticsAction.decrease);
    expect(sought, closeTo(5 / 12, 0.0001));
    tester.semantics.performAction(slider, ui.SemanticsAction.increase);
    expect(sought, closeTo(7 / 12, 0.0001));
    expect(releases, 2);
  });

  testWidgets('independent review discloses selected recipients before returning a send request', (tester) async {
    String? request;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secondLookProvider('dsh').overrideWith((ref) => const [(id: 'codex', name: 'Codex')]),
        ],
        child: _surface(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => request = await showSecondLookSheet(context, self: 'dsh'),
              child: const Text('Open review'),
            ),
          ),
        ),
      ),
    );
    final context = tester.element(find.text('Open review'));
    final l10n = L10n.of(context);
    await tester.tap(find.text('Open review'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.hiveLookGo));
    await tester.pumpAndSettle();
    expect(find.text(l10n.hiveAccessReviewDisclosure('Codex')), findsOneWidget);
    expect(request, isNull);
    await tester.tap(find.text(MaterialLocalizations.of(context).cancelButtonLabel));
    await tester.pumpAndSettle();
    expect(find.text(l10n.hiveLook), findsOneWidget);
    expect(request, isNull);
    await tester.tap(find.text(l10n.hiveLookGo));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(l10n.hiveLookGo)));
    await tester.pumpAndSettle();
    expect(request, l10n.hiveLookAsk('Codex'));
  });

  testWidgets('recipient accessibility action opens a named list without using the radial gesture', (tester) async {
    String? chosen;
    await tester.pumpWidget(
      _surface(
        Builder(
          builder: (context) {
            final l10n = L10n.of(context);
            return Center(
              child: HiveDial(
                options: [
                  (id: null, agent: '', name: l10n.hiveEverybody),
                  (id: 'codex', agent: 'codex', name: 'Codex'),
                ],
                selected: null,
                onChanged: (value) => chosen = value,
                semanticLabel: l10n.hiveRecipientKey(l10n.hiveEverybody),
                child: const SizedBox(width: 40, height: 40),
              ),
            );
          },
        ),
      ),
    );
    final l10n = L10n.of(tester.element(find.byType(HiveDial)));
    tester.semantics.longPress(find.semantics.byLabel(l10n.hiveRecipientKey(l10n.hiveEverybody)));
    await tester.pumpAndSettle();
    expect(find.text(l10n.hiveAccessChooseRecipient), findsOneWidget);
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    expect(chosen, 'codex');
  });

  testWidgets('known and unknown host failures never speak raw host error details', (tester) async {
    await tester.pumpWidget(_surface(const Text('probe')));
    final l10n = L10n.of(tester.element(find.text('probe')));
    const raw = 'private-test-path secret-test-message';
    final tooLarge = hiveFailureReason(l10n, const DshRemoteException('hive/too-large', raw));
    final unknown = hiveFailureReason(l10n, const DshRemoteException('unknown-test-error', raw));
    expect(tooLarge, l10n.hiveAccessAttachmentLimit);
    expect(unknown, l10n.hiveAccessActionFailed);
    expect('$tooLarge $unknown', isNot(contains(raw)));
  });
}
