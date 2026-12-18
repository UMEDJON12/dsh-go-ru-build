import 'dart:async';
import 'dart:ui' as ui;

import 'package:dsh_app/ui/chat/composer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  testWidgets('21: the actual editable node pastes and sets text before a tap, with no IME or send', (tester) async {
    final controller = TextEditingController(text: 'aЖb')
      ..selection = const TextSelection(baseOffset: 1, extentOffset: 2);
    final focus = FocusNode();
    final clipboard = Completer<Map<String, String>?>();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    var reads = 0;
    var sends = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.getData') {
        reads++;
        return clipboard.future;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Composer(
            controller: controller,
            focusNode: focus,
            connected: true,
            running: false,
            onSend: () => sends++,
            onStop: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    final nodes = tester.semantics.simulatedAccessibilityTraversal();
    final field = nodes.singleWhere((x) => x.getSemanticsData().flagsCollection.isTextField);
    expect(field.getSemanticsData().hasAction(ui.SemanticsAction.paste), isTrue);
    expect(field.getSemanticsData().hasAction(ui.SemanticsAction.setText), isTrue);
    expect(focus.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(reads, 0);
    field.owner!.performAction(field.id, ui.SemanticsAction.paste);
    clipboard.complete({'text': 'ёж🙂'});
    await tester.pump();
    await tester.pump();
    expect(reads, 1);
    expect(controller.text, 'aёж🙂b');
    expect(focus.hasFocus, isFalse);
    field.owner!.performAction(field.id, ui.SemanticsAction.setText, 'Другая строка');
    await tester.pump();
    expect(controller.text, 'Другая строка');
    expect(focus.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(sends, 0);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
