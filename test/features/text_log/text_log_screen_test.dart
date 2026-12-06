import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/features/text_log/data/draft_inbox.dart';
import 'package:opennutritracker/features/text_log/domain/meal_draft.dart';
import 'package:opennutritracker/features/text_log/presentation/text_log_entry_card.dart';
import 'package:opennutritracker/features/text_log/presentation/text_log_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/fake_dictation_service.dart';

Widget _app(Widget home) => MaterialApp(
  theme: buildAppTheme(AppPalette.light),
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ],
  supportedLocales: S.supportedLocales,
  home: home,
);

String _draftJson(String id, String text, {String status = 'draft'}) =>
    '{"v":1,"id":"$id","source":"z0live","text":"$text","meal":"lunch",'
    '"created":"2026-12-05T12:00:00-06:00","status":"$status"}';

void main() {
  testWidgets('typing a sentence makes one draft row per food, with a range', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(TextLogScreen(dictation: FakeDictationService())),
    );
    await tester.enterText(
      find.byKey(const Key('text-log-input')),
      'two eggs, toast with butter, half an avocado',
    );
    await tester.tap(find.byKey(const Key('text-log-parse')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      expect(find.byKey(Key('text-log-item-$i')), findsOneWidget);
    }
    expect(find.textContaining('95% range'), findsNWidgets(5)); // 4 + total
    expect(find.byKey(const Key('text-log-where')), findsOneWidget);
    // Nothing is logged yet: the confirm button only opens the sheet.
    expect(find.text('Review and log'), findsOneWidget);
    await tester.tap(find.byKey(const Key('text-log-remove-2'))); // butter
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('text-log-item-2')), findsNothing);
  });

  testWidgets('speaking fills the box and reads it', (tester) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final fake = FakeDictationService();
    await tester.pumpWidget(_app(TextLogScreen(dictation: fake)));
    await tester.tap(find.byTooltip('Speak your meal'));
    await tester.pump();
    fake.hear('a cup of rice and 150 grams of salmon', isFinal: true);
    fake.endSegment();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('text-log-item-0')), findsOneWidget);
    expect(find.byKey(const Key('text-log-item-1')), findsOneWidget);
  });

  group('inbox', () {
    late Directory tmp;
    late DraftInbox inbox;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('meal-inbox');
      inbox = DraftInbox(Directory('${tmp.path}/meal-inbox'))
        ..dir.createSync(recursive: true);
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test(
      'only valid drafts are listed; confirm retires, dismiss deletes',
      () async {
        File(
          '${inbox.dir.path}/a1.json',
        ).writeAsStringSync(_draftJson('a1', 'two eggs'));
        File(
          '${inbox.dir.path}/b2.json',
        ).writeAsStringSync(_draftJson('b2', 'toast', status: 'confirmed'));
        File('${inbox.dir.path}/c3.json').writeAsStringSync('not json');
        // File name must equal the id.
        File(
          '${inbox.dir.path}/other.json',
        ).writeAsStringSync(_draftJson('d4', 'rice'));
        final pending = await inbox.pending();
        expect(pending.map((d) => d.id), ['a1']);
        expect(pending.single.meal, 'lunch');

        await inbox.markConfirmed(pending.single);
        expect(await inbox.pending(), isEmpty);
        expect(File('${inbox.dir.path}/done/a1.json').existsSync(), isTrue);

        File(
          '${inbox.dir.path}/e5.json',
        ).writeAsStringSync(_draftJson('e5', 'x'));
        final e5 = (await inbox.pending()).single;
        await inbox.dismiss(e5);
        expect(await inbox.pending(), isEmpty);
      },
    );

    test('draft contract rejects bad ids, versions and empty text', () {
      expect(MealDraft.tryParse(_draftJson('../x', 'rice')), isNull);
      expect(MealDraft.tryParse(_draftJson('ok', '  ')), isNull);
      expect(
        MealDraft.tryParse('{"v":3,"id":"ok","text":"rice","status":"draft"}'),
        isNull,
      );
    });

    testWidgets('a z0live draft shows on the card and opens parsed', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      // Real file IO needs the real async zone.
      await tester.runAsync(() async {
        File('${inbox.dir.path}/20261205T1200-ab12.json').writeAsStringSync(
          _draftJson('20261205T1200-ab12', 'two eggs, toast with butter'),
        );
      });
      await tester.pumpWidget(
        _app(Scaffold(body: TextLogEntryCard(openInbox: () async => inbox))),
      );
      // Each real file read needs a turn of the real event loop, then a pump
      // for the widget to see the result.
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      final tile = find.byKey(const Key('text-log-pending-20261205T1200-ab12'));
      expect(tile, findsOneWidget);
      expect(find.textContaining('Draft lunch from z0live'), findsOneWidget);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('text-log-draft-banner')), findsOneWidget);
      expect(find.byKey(const Key('text-log-item-0')), findsOneWidget);
      expect(find.byKey(const Key('text-log-item-2')), findsOneWidget);
      // Opening it did not retire it.
      expect(await tester.runAsync(() => inbox.pending()), hasLength(1));
    });
  });
}
