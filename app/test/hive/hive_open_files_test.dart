import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show SemanticsAction;

import 'package:dsh_app/desktop/platform.dart' show debugDesktop;
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/agent_backend_state.dart' show agentNewChatCwdProvider;
import 'package:dsh_app/state/attachments.dart';
import 'package:dsh_app/state/hive_state.dart';
import 'package:dsh_app/state/hosts_state.dart' show HostRef, activeHostProvider, ActiveHostController;
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/hive/new_room_sheet.dart';
import 'package:dsh_app/ui/theme/app_theme.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Host extends ActiveHostController {
  @override
  HostRef build() => HostRef.local;
}

class _Settings extends SettingsController {
  @override
  AppSettings build() => const AppSettings(loaded: true);
}

class _Picker implements AttachmentPicker {
  final pendingFile = Completer<PickedAttachments>();
  @override
  Future<List<DraftAttachment>> pickImages({required int limit}) async => [
    DraftAttachment(name: 'photo.png', mediaType: 'image/png', bytes: Uint8List.fromList([1, 2])),
  ];

  @override
  Future<PickedAttachments> pickFiles({int limit = maxAttachments, int heldBytes = 0}) => pendingFile.future;

  @override
  Future<DraftAttachment?> takePhoto() async => null;

  @override
  Future<String?> pickTextFile({int maxBytes = 64 * 1024}) async => null;
}

class _Watch implements HiveWatch {
  final opens = <Map<Symbol, dynamic>>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #openRoom) {
      opens.add(invocation.namedArguments);
      return Future<String>.value('r1');
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  setUp(() => debugDesktop = false);
  tearDown(() => debugDesktop = null);
  testWidgets('the new-group sheet confirms actual files before sending the first task', (tester) async {
    final watch = _Watch();
    final picker = _Picker();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          attachmentPickerProvider.overrideWithValue(picker),
          settingsProvider.overrideWith(_Settings.new),
          activeHostProvider.overrideWith(_Host.new),
          agentNewChatCwdProvider.overrideWithValue('/work'),
          hiveSourcesProvider.overrideWith(
            (_) => [
              HiveSource(
                host: HostRef.local,
                name: 'Локальный',
                phone: true,
                watch: watch,
                view: const HiveHostView(
                  id: 'phone',
                  name: 'Локальный',
                  agents: [(id: 'codex', label: 'Codex')],
                  sessions: [],
                  rooms: {},
                  talk: [],
                  roomOpenFiles: true,
                  attachments: (maxFiles: 4, maxFileBytes: 128, maxMessageBytes: 256),
                ),
              ),
            ],
          ),
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          theme: buildDarkTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(onPressed: () => showNewRoomSheet(context), child: const Text('Open')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final l10n = L10n.of(tester.element(find.byType(TextField)));
    await tester.enterText(find.byType(TextField), 'Прочитай файл');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();

    Future<void> pick(String label) async {
      final add = find.bySemanticsLabel(l10n.hiveOpenFilesAdd);
      await tester.ensureVisible(add);
      expect(tester.getSemantics(add).getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await pick(l10n.hiveFilesPictures);
    await pick(l10n.hiveFilesFiles);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, l10n.hiveNewRoomStart)).onPressed, isNull);
    expect(watch.opens, isEmpty);
    picker.pendingFile.complete(
      PickedAttachments([
        DraftAttachment(name: 'notes.txt', bytes: Uint8List.fromList([3, 4])),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('photo.png'), findsOneWidget);
    expect(find.text('notes.txt'), findsOneWidget);
    final remove = find.byTooltip(l10n.hiveFilesRemove('photo.png'));
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    expect(watch.opens, isEmpty);
    await tester.pumpAndSettle();
    expect(find.text('photo.png'), findsNothing);

    Future<void> start() async {
      final button = find.widgetWithText(FilledButton, l10n.hiveNewRoomStart).last;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await start();
    expect(find.text(l10n.hiveOpenFilesConfirm), findsOneWidget);
    expect(find.textContaining('notes.txt').last, findsOneWidget);
    expect(watch.opens, isEmpty);
    await tester.tap(
      find
          .widgetWithText(
            TextButton,
            MaterialLocalizations.of(tester.element(find.byType(AlertDialog))).cancelButtonLabel,
          )
          .last,
    );
    await tester.pumpAndSettle();
    expect(watch.opens, isEmpty);
    expect(find.text('notes.txt'), findsOneWidget);

    await start();
    await start();
    final request = watch.opens.single;
    expect(request[#text], 'Прочитай файл');
    final files = request[#attachments] as List<HiveAttachment>;
    expect(files.single.name, 'notes.txt');
    expect(files.single.bytes, [3, 4]);
    expect(files.single.mediaType, 'application/octet-stream');
  });
}
