import 'package:dsh_app/ui/common/active_transition.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Переключение карточки не оставляет доступных кнопок и клавиатурного фокуса за ней', (tester) async {
    final first = FocusNode(debugLabel: 'Старая кнопка');
    final second = FocusNode(debugLabel: 'Новая кнопка');
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    final selected = <String>[];
    Widget page(bool old) {
      final label = old ? 'Старая карточка' : 'Новая карточка';
      return MaterialApp(
        home: Scaffold(
          body: AnimatedSwitcher(
            layoutBuilder: ActiveTransition.stack,
            duration: const Duration(milliseconds: 500),
            child: TextButton(
              key: ValueKey(label),
              focusNode: old ? first : second,
              onPressed: () => selected.add(label),
              child: Text(label),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(page(true));
    first.requestFocus();
    await tester.pump();
    expect(first.hasFocus, isTrue);
    await tester.pumpWidget(page(false));
    await tester.pump(const Duration(milliseconds: 80));
    // The outgoing visual is still being painted, but not accessible.
    expect(find.text('Старая карточка'), findsOneWidget);
    expect(first.canRequestFocus, isFalse);
    expect(first.hasFocus, isFalse);
    expect(second.canRequestFocus, isTrue);
    final actions = tester.semantics
        .simulatedAccessibilityTraversal()
        .where((n) => n.getSemanticsData().hasAction(SemanticsAction.tap))
        .toList();
    expect(actions.map((n) => n.label), ['Новая карточка']);
    final current = actions.single;
    current.owner!.performAction(current.id, SemanticsAction.tap);
    await tester.pump();
    expect(selected, ['Новая карточка']);
    await tester.pumpAndSettle();
    expect(find.text('Старая карточка'), findsNothing);
    expect(tester.getSemantics(find.byType(TextButton)).id, current.id);
  });
}
