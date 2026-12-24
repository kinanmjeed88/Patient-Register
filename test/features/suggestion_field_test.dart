import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/features/suggestions/data/fake_suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/providers/suggestions_providers.dart';
import 'package:clinic_app/features/suggestions/ui/suggestion_field.dart';

void main() {
  testWidgets('selecting a full-value suggestion does not reopen the menu',
      (tester) async {
    const scope = SuggestionScopes.drugNote;
    const savedSentence = 'Take one tablet every morning after breakfast';
    final repository = FakeSuggestionsRepository();
    await repository.record(scope, [savedSentence]);
    final controller = TextEditingController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.ltr,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SuggestionField(
                  controller: controller,
                  scope: scope,
                  textDirection: TextDirection.ltr,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'Take one');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    final option = find.byKey(ValueKey('suggestion-$scope-$savedSentence'));
    expect(option, findsOneWidget);

    await tester.tap(option);
    await tester.pump();
    expect(controller.text, savedSentence);
    expect(option, findsNothing);

    // Wait longer than the debounce interval: selection must not issue a
    // second query and show the same full sentence again.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(option, findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('suggestions appear below the field, never above it',
      (tester) async {
    const scope = SuggestionScopes.drugNote;
    const saved = 'Take one tablet';
    final repository = FakeSuggestionsRepository();
    await repository.record(scope, [saved]);
    final controller = TextEditingController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.ltr,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SuggestionField(
                  controller: controller,
                  scope: scope,
                  textDirection: TextDirection.ltr,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'Take');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    final option =
        find.byKey(const ValueKey('suggestion-rx.drug_note-$saved'));
    expect(option, findsOneWidget);

    final fieldBottom =
        tester.getBottomLeft(find.byType(TextFormField)).dy;
    final optionTop = tester.getTopLeft(option).dy;
    expect(
      optionTop,
      greaterThanOrEqualTo(fieldBottom - 1),
      reason: 'the menu hangs below its field',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('a delayed stale lookup cannot replace newer suggestions',
      (tester) async {
    const scope = SuggestionScopes.drugNote;
    final repository = _DelayedSuggestionsRepository();
    final controller = TextEditingController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SuggestionField(controller: controller, scope: scope),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'a');
    await tester.pump(const Duration(milliseconds: 250));
    expect(repository.slowLookup, isNotNull);

    await tester.enterText(find.byType(TextFormField), 'b');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    final currentOption = find.byKey(
      const ValueKey('suggestion-rx.drug_note-Banana sentence'),
    );
    expect(currentOption, findsOneWidget);

    repository.slowLookup!.complete(['Apple sentence']);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(currentOption, findsOneWidget);
    expect(
      find.byKey(const ValueKey('suggestion-rx.drug_note-Apple sentence')),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('a press-and-hold on a suggestion still selects it',
      (tester) async {
    const scope = SuggestionScopes.drugName;
    const saved = 'Panadol 500 mg';
    final repository = FakeSuggestionsRepository();
    await repository.record(scope, [saved]);
    final controller = TextEditingController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.ltr,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SuggestionField(
                  controller: controller,
                  scope: scope,
                  textDirection: TextDirection.ltr,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'Pan');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    final option = find.byKey(ValueKey('suggestion-$scope-$saved'));
    expect(option, findsOneWidget);

    // Press and hold well past the 180ms blur delay before releasing:
    // selection happens on press, so the choice still lands (this is
    // the Windows mouse-click failure mode).
    final gesture = await tester.startGesture(tester.getCenter(option));
    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.text, saved);
    await gesture.up();
    await tester.pump();
    expect(controller.text, saved);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('Arabic keyboard typing converts to English in drug fields',
      (tester) async {
    const scope = SuggestionScopes.drugName;
    final repository = FakeSuggestionsRepository();
    final controller = TextEditingController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.ltr,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SuggestionField(
                  controller: controller,
                  scope: scope,
                  textDirection: TextDirection.ltr,
                  convertArabicKeyboard: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // "dexamethasone" typed while the keyboard layout is Arabic.
    await tester.enterText(find.byType(TextFormField), 'يثءشةثفآشسخىث');
    await tester.pump();
    expect(controller.text, 'dexamethasone');

    // English typing is untouched.
    await tester.enterText(find.byType(TextFormField), 'Paracetamol');
    await tester.pump();
    expect(controller.text, 'Paracetamol');

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('capitalizeFirst uppercases the first typed letter',
      (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsRepositoryProvider
              .overrideWithValue(FakeSuggestionsRepository()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SuggestionField(
              controller: controller,
              scope: SuggestionScopes.drugName,
              capitalizeFirst: true,
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'panadol 500');
    await tester.pump();
    expect(controller.text, 'Panadol 500');

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('converted Arabic drug names are capitalized too',
      (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsRepositoryProvider
              .overrideWithValue(FakeSuggestionsRepository()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SuggestionField(
              controller: controller,
              scope: SuggestionScopes.drugName,
              convertArabicKeyboard: true,
              capitalizeFirst: true,
            ),
          ),
        ),
      ),
    );

    // 'r' and 'e' typed on an Arabic keyboard, converted then capitalized.
    await tester.enterText(find.byType(TextFormField), 'قث');
    await tester.pump();
    expect(controller.text, 'Re');

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('convertToArabicKeyboard converts English keys on Windows',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final controller = TextEditingController();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            suggestionsRepositoryProvider
                .overrideWithValue(FakeSuggestionsRepository()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SuggestionField(
                controller: controller,
                scope: SuggestionScopes.drugNote,
                convertToArabicKeyboard: true,
              ),
            ),
          ),
        ),
      );

      // Notes are Arabic: f (ب) + b (لا) typed while the layout is
      // English must land as Arabic on Windows.
      await tester.enterText(find.byType(TextFormField), 'fb');
      await tester.pump();
      expect(controller.text, 'بلا');

      // Already-Arabic text passes through untouched.
      await tester.enterText(find.byType(TextFormField), 'بعد');
      await tester.pump();
      expect(controller.text, 'بعد');

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('convertToArabicKeyboard is inert off Windows', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsRepositoryProvider
              .overrideWithValue(FakeSuggestionsRepository()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SuggestionField(
              controller: controller,
              scope: SuggestionScopes.drugNote,
              convertToArabicKeyboard: true,
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'fb');
    await tester.pump();
    expect(controller.text, 'fb');

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('arrow keys move the highlight and Enter selects',
      (tester) async {
    const scope = SuggestionScopes.drugName;
    final repository = FakeSuggestionsRepository();
    await repository.record(scope, ['Panadol 500 mg', 'Paracetamol 500 mg']);
    final controller = TextEditingController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.ltr,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SuggestionField(
                  controller: controller,
                  scope: scope,
                  textDirection: TextDirection.ltr,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'Pa');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('suggestion-$scope-Panadol 500 mg')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('suggestion-$scope-Paracetamol 500 mg')),
        findsOneWidget);

    // Down, down, up lands back on the first option; Enter accepts it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.text, 'Panadol 500 mg');

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('Arabic-layout typing still finds English suggestions',
      (tester) async {
    const scope = SuggestionScopes.drugName;
    final repository = FakeSuggestionsRepository();
    await repository.record(scope, ['Panadol 500 mg']);
    final controller = TextEditingController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.ltr,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SuggestionField(
                  controller: controller,
                  scope: scope,
                  textDirection: TextDirection.ltr,
                  convertArabicKeyboard: true,
                  capitalizeFirst: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // "pan" typed on an Arabic keyboard (ح=P, ش=A, ى=N) converts to Pan,
    // which then matches the saved English drug name.
    await tester.enterText(find.byType(TextFormField), 'حشى');
    await tester.pump();
    expect(controller.text, 'Pan');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    final option = find.byKey(const ValueKey('suggestion-$scope-Panadol 500 mg'));
    expect(option, findsOneWidget);

    await tester.tap(option);
    await tester.pump();
    expect(controller.text, 'Panadol 500 mg');

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('single-line fields keep long text in full', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsRepositoryProvider
              .overrideWithValue(FakeSuggestionsRepository()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SuggestionField(
              controller: controller,
              scope: SuggestionScopes.chiefComplaint,
            ),
          ),
        ),
      ),
    );

    expect(
      tester.widget<SuggestionField>(find.byType(SuggestionField)).maxLines,
      1,
    );
    final longText = 'chest pain ${'x' * 300}';
    await tester.enterText(find.byType(TextFormField), longText);
    await tester.pump();
    expect(controller.text, longText);
    expect(controller.text.length, longText.length);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  test('complete medicine fields are independently suggested by their prefix',
      () async {
    final repository = FakeSuggestionsRepository();
    const drugName = 'Aspirin tablet 100 mg';
    const drugNote = 'Take one tablet every morning after breakfast';
    const reviewAfter = 'بعد أسبوعين من بدء العلاج';

    await repository.record(SuggestionScopes.drugName, [drugName]);
    await repository.record(SuggestionScopes.drugNote, [drugNote]);
    await repository.record(SuggestionScopes.reviewAfter, [reviewAfter]);

    expect(await repository.suggest(SuggestionScopes.drugName, 'Aspi'),
        [drugName]);
    expect(await repository.suggest(SuggestionScopes.drugNote, 'Take one'),
        [drugNote]);
    expect(await repository.suggest(SuggestionScopes.reviewAfter, 'بعد أسبوع'),
        [reviewAfter]);
    expect(await repository.suggest(SuggestionScopes.drugNote, 'after'), isEmpty);
  });
}

class _DelayedSuggestionsRepository implements SuggestionsRepository {
  Completer<List<String>>? slowLookup;

  @override
  Future<List<String>> suggest(String scope, String prefix, {int limit = 8}) {
    if (prefix == 'a') {
      slowLookup = Completer<List<String>>();
      return slowLookup!.future;
    }
    return Future.value(['Banana sentence']);
  }

  @override
  Future<void> record(String scope, List<String> values) async {}
}
