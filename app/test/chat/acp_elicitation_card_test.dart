import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/chat/agent/acp_elicitation_card.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

UserQuestionRequest _sampleRequest({
  String eventId = 'acp-form-1',
  String? message = 'Уточните детали перед стартом',
  required List<UserQuestion> questions,
  Map<String, Object?> extraRaw = const {},
}) => UserQuestionRequest(
  eventId: eventId,
  sessionId: '',
  questions: questions,
  raw: {
    'requestId': eventId,
    'kind': 'acp-elicitation',
    if (message != null) 'message': message,
    'questions': [
      for (final q in questions)
        {
          'question': q.question,
          'detail': q.detail,
          'header': q.header,
          'multiSelect': q.multiSelect,
          'required': q.required,
          'fieldKind': q.fieldKind,
          'hasOther': q.hasOther,
          'otherTitle': q.otherTitle,
          'otherDescription': q.otherDescription,
          'skipOptionLabel': q.skipOptionLabel,
          'error': q.error,
          'hideCustomInput': !q.hasOther && q.options.isNotEmpty,
          'options': [
            for (final o in q.options) {'label': o.label, if (o.description != null) 'description': o.description},
          ],
        },
    ],
    ...extraRaw,
  },
);

void main() {
  setUpAll(loadTestFonts);

  testWidgets('oneOf, anyOf, paired *_other, multi-question, accept, decline, cancel, and Jieshuo+ Semantics', (
    tester,
  ) async {
    AppLocale.use(AppLocale.ru);
    addTearDown(() => AppLocale.use(AppLocale.zhCN));
    usePhoneView(tester);
    final semHandle = tester.ensureSemantics();
    try {
      List<QuestionAnswer>? submitted;
      UserQuestionRequest? declined;
      UserQuestionRequest? cancelled;
      var stopped = 0;
      var focusReturned = 0;

      final longLabel =
          'Очень длинный вариант ответа, который должен полностью переноситься на несколько строк без обрезки многоточием для Jieshuo+ и TalkBack';
      final request = _sampleRequest(
        questions: [
          UserQuestion(
            id: 'q0',
            question: 'Куда разместить карточку?',
            fieldKind: 'choice',
            required: true,
            hasOther: true,
            otherTitle: 'Свой вариант расположения',
            options: [
              QuestionOption(longLabel, 'Рекомендуемый вариант над полем ввода'),
              const QuestionOption('В потоке чата', 'Обычная карточка в списке сообщений'),
            ],
          ),
          const UserQuestion(
            id: 'q1',
            question: 'Какие проверки включить?',
            fieldKind: 'multi',
            multiSelect: true,
            required: true,
            hasOther: true,
            options: [
              QuestionOption('Юнит-тесты Node.js', null),
              QuestionOption('Тесты Flutter', null),
            ],
          ),
          const UserQuestion(
            id: 'q2',
            question: 'Комментарий (необязательно)',
            fieldKind: 'text',
            required: false,
            skipOptionLabel: 'Пропустить',
            options: [QuestionOption('Пропустить', 'Оставить поле пустым')],
          ),
        ],
      );

      await tester.pumpWidget(
        testApp(
          Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: AcpElicitationCard(
                request: request,
                running: true,
                onSubmit: (_, answers) async => submitted = answers,
                onDecline: (req) async => declined = req,
                onCancel: (req) async => cancelled = req,
                onStop: () => stopped++,
                onFocusReturn: () => focusReturned++,
              ),
            ),
          ),
        ),
      );
      await pumpFrames(tester);

      // Long text renders with full wrapping (no ellipsis overflow)
      final longText = tester.widget<Text>(find.text(longLabel));
      expect(longText.maxLines, isNull);
      expect(longText.overflow, isNull);
      expect(longText.softWrap, isTrue);

      // Synthetic "Пропустить" option is hidden for optional standalone field
      expect(find.byKey(const ValueKey('acp-option-2-0')), findsNothing);

      // Radio button Semantics (mutually exclusive, initially unchecked)
      final opt0 = tester.getSemantics(find.byKey(const ValueKey('acp-option-0-0')));
      final opt0Data = opt0.getSemanticsData();
      expect(opt0Data.label, contains(longLabel));
      expect(opt0Data.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
      expect(opt0Data.flagsCollection.isChecked, ui.CheckedState.isFalse);

      // Checkbox Semantics (not mutually exclusive)
      final opt10 = tester.getSemantics(find.byKey(const ValueKey('acp-option-1-0')));
      final opt10Data = opt10.getSemanticsData();
      expect(opt10Data.flagsCollection.isInMutuallyExclusiveGroup, isFalse);
      expect(opt10Data.flagsCollection.isChecked, ui.CheckedState.isFalse);

      // Attempting submit before filling required fields shows validation message
      await tester.tap(find.byKey(const ValueKey('acp-elicitation-submit')));
      await pumpFrames(tester);
      expect(submitted, isNull);
      expect(find.text('Заполните все обязательные вопросы'), findsOneWidget);

      // Answer q0 via radio tap + custom *_other, q1 via both checkboxes, leave optional q2 blank
      await tester.tap(find.byKey(const ValueKey('acp-option-0-0')));
      await pumpFrames(tester);
      expect(
        tester.getSemantics(find.byKey(const ValueKey('acp-option-0-0'))).getSemanticsData().flagsCollection.isChecked,
        ui.CheckedState.isTrue,
      );

      await tester.enterText(find.byKey(const ValueKey('acp-custom-0')), 'Дополнительное уточнение');
      await tester.ensureVisible(find.byKey(const ValueKey('acp-option-1-0')));
      await tester.tap(find.byKey(const ValueKey('acp-option-1-0')));
      await tester.tap(find.byKey(const ValueKey('acp-option-1-1')));
      await pumpFrames(tester);

      // Submit
      await tester.tap(find.byKey(const ValueKey('acp-elicitation-submit')));
      await pumpFrames(tester);
      expect(submitted, isNotNull);
      expect(submitted!.length, 3);
      expect(submitted![0].selected, [longLabel]);
      expect(submitted![0].custom, 'Дополнительное уточнение');
      expect(submitted![1].selected, ['Юнит-тесты Node.js', 'Тесты Flutter']);
      expect(submitted![2].selected, isEmpty);
      expect(submitted![2].custom, isNull);
      expect(focusReturned, 1);

      // Skip (decline)
      await tester.tap(find.byKey(const ValueKey('acp-elicitation-skip')));
      await pumpFrames(tester);
      expect(declined, same(request));
      expect(focusReturned, 2);

      // Cancel
      await tester.tap(find.byKey(const ValueKey('acp-elicitation-cancel')));
      await pumpFrames(tester);
      expect(cancelled, same(request));
      expect(focusReturned, 3);

      // Stop button while running
      await tester.tap(find.byKey(const ValueKey('acp-elicitation-stop')));
      await pumpFrames(tester);
      expect(stopped, 1);
    } finally {
      semHandle.dispose();
    }
  });

  testWidgets('required choice with paired *_other can be submitted with custom text alone', (tester) async {
    AppLocale.use(AppLocale.ru);
    addTearDown(() => AppLocale.use(AppLocale.zhCN));
    usePhoneView(tester);
    List<QuestionAnswer>? submitted;

    final request = _sampleRequest(
      questions: const [
        UserQuestion(
          id: 'q0',
          question: 'Выберите подход',
          fieldKind: 'choice',
          required: true,
          hasOther: true,
          options: [QuestionOption('Вариант А', null), QuestionOption('Вариант Б', null)],
        ),
      ],
    );

    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: AcpElicitationCard(
              request: request,
              onSubmit: (_, answers) async => submitted = answers,
              onDecline: (_) async {},
              onCancel: (_) async {},
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);

    await tester.enterText(find.byKey(const ValueKey('acp-custom-0')), 'Мой собственный вариант');
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey('acp-elicitation-submit')));
    await pumpFrames(tester);

    expect(submitted, isNotNull);
    expect(submitted!.single.selected, isEmpty);
    expect(submitted!.single.custom, 'Мой собственный вариант');
  });
}
