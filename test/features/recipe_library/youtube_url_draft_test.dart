import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/features/recipe_library/data/recipe_library.dart';
import 'package:opennutritracker/features/recipe_library/domain/recipe_card.dart';
import 'package:opennutritracker/features/recipe_library/domain/shared_link.dart';
import 'package:opennutritracker/features/recipe_library/presentation/recipe_card_screen.dart';
import 'package:opennutritracker/features/text_log/data/draft_inbox.dart';
import 'package:opennutritracker/features/text_log/domain/meal_draft.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The two cooking videos Kevin asked about (2026-12-05), each in both URL
/// shapes the share sheet and the address bar produce. A pasted or shared link
/// must reach the same v2 draft + dedupe key, show a 95% kcal range on the
/// confirm screen, and log nothing until the tap.
const _cases = <(String, String)>[
  ('https://youtu.be/cgJqkRD_KgI', 'cgJqkRD_KgI'),
  ('https://youtu.be/hD8AKkMetvE?si=abc123', 'hD8AKkMetvE'),
  ('https://www.youtube.com/watch?v=cgJqkRD_KgI', 'cgJqkRD_KgI'),
  ('https://www.youtube.com/watch?v=hD8AKkMetvE&t=42s', 'hD8AKkMetvE'),
];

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

RecipeCard _card(String id) => RecipeCard(
  id: id,
  url: SharedLink.watchUrl(id),
  title: 'Meal prep bowl',
  channel: 'The Nard Dog Cooks',
  ingredients: const ['2 eggs', '1 cup rice', '1 avocado'],
  steps: const ['Cook the rice'],
  added: DateTime(2026, 12, 6),
  basis: 'description',
);

void main() {
  group('both YouTube URL shapes reach the same video id', () {
    for (final (shared, id) in _cases) {
      test(shared, () {
        expect(SharedLink.youtubeId(shared), id);
        expect(SharedLink.youtubeId('Look at this $shared'), id);
        expect(SharedLink.watchUrl(id), 'https://www.youtube.com/watch?v=$id');
      });
    }

    test('the two shapes of one video are one recipe-library entry', () async {
      final tmp = Directory.systemTemp.createTempSync('yt-url');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final lib = RecipeLibrary(File('${tmp.path}/recipe-library.json'));
      for (final (shared, _) in _cases) {
        await lib.add(_card(SharedLink.youtubeId(shared)!));
      }
      expect((await lib.all()).map((c) => c.id).toSet(), {
        'cgJqkRD_KgI',
        'hD8AKkMetvE',
      });
    });
  });

  group('I ate this: v2 draft, 95% range, nothing logged without the tap', () {
    for (final (shared, id) in _cases) {
      testWidgets(shared, (tester) async {
        tester.view.physicalSize = const Size(1080, 6000);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.reset);
        final tmp = Directory.systemTemp.createTempSync('yt-draft');
        addTearDown(() => tmp.deleteSync(recursive: true));
        final inbox = DraftInbox(Directory('${tmp.path}/meal-inbox'));
        final lib = RecipeLibrary(File('${tmp.path}/recipe-library.json'));
        final videoId = SharedLink.youtubeId(shared)!;
        expect(videoId, id);

        await tester.pumpWidget(
          _app(
            RecipeCardScreen(
              card: _card(videoId),
              library: lib,
              openInbox: () async => inbox,
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () async => expect(await inbox.pending(), isEmpty),
        );

        await tester.runAsync(() async {
          await tester.tap(find.byKey(const Key('recipe-card-ate')));
          // Real file IO: wait for the draft to land (up to 5 s), not a fixed sleep.
          for (var i = 0; i < 50 && (await inbox.pending()).isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        });
        await tester.pumpAndSettle();

        // The confirm screen shows the on-device 95% range and still asks for the tap.
        expect(find.byKey(const Key('text-log-range')), findsOneWidget);
        expect(find.textContaining('95% range'), findsWidgets);
        expect(find.text('Review and log'), findsOneWidget);

        await tester.runAsync(() async {
          final pending = await inbox.pending();
          expect(
            pending,
            hasLength(1),
            reason: 'one draft, not yet a diary row',
          );
          final d = pending.single;
          expect(d.url, SharedLink.watchUrl(id));
          expect(d.source, 'share');
          expect(d.allSources, ['share']);
          expect(d.key, MealDraft.normKey(d.text));
        });
      });
    }
  });
}
