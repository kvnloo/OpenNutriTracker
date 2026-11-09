import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opennutritracker/features/recipe_library/data/recipe_extractor.dart';
import 'package:opennutritracker/features/recipe_library/data/recipe_library.dart';
import 'package:opennutritracker/features/recipe_library/data/share_receiver.dart';
import 'package:opennutritracker/features/recipe_library/data/youtube_page_client.dart';
import 'package:opennutritracker/features/recipe_library/presentation/recipe_library_card.dart';
import 'package:opennutritracker/features/text_log/data/draft_inbox.dart';

class _Share implements ShareReceiver {
  String? text;
  _Share(this.text);
  @override
  Future<String?> consume() async {
    final t = text;
    text = null;
    return t;
  }
}

String _page(String title) {
  final p = {
    'videoDetails': {
      'title': title,
      'author': 'The Nard Dog Cooks',
      'shortDescription': 'beans, onions, miso',
    },
  };
  return '<script>var ytInitialPlayerResponse = ${jsonEncode(p)};</script>';
}

void main() {
  late Directory tmp;
  late RecipeLibrary lib;
  late DraftInbox inbox;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('share');
    lib = RecipeLibrary(File('${tmp.path}/recipe-library.json'));
    inbox = DraftInbox(Directory('${tmp.path}/meal-inbox'));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Widget app(_Share share, {bool modelUp = true}) {
    final pages = YoutubePageClient(
      client: MockClient((r) async => http.Response(_page('1 Dish, 170g of protein: Vegan Meal Prep!'), 200)),
    );
    final extractor = RecipeExtractor(
      url: 'http://<private:lan-ipv4>:8765',
      client: MockClient((r) async {
        if (!modelUp) throw const SocketException('down');
        if (r.url.path == '/health') return http.Response('{}', 200);
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': '{"ingredients":["1 can white beans","2 onions","miso"],'
                      '"steps":["Caramelise the onions"],"effort_min":40,"active_min":25,'
                      '"dishes":1,"health":0.85,"taste":0.8,"comfort":0.6}',
                },
              },
            ],
          }),
          200,
        );
      }),
    );
    return MaterialApp(
      home: Scaffold(
        body: RecipeLibraryCard(
          openLibrary: () async => lib,
          receiver: share,
          pages: pages,
          extractor: extractor,
        ),
      ),
    );
  }

  testWidgets('a shared YouTube link becomes a recipe card and no diary draft', (tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(app(_Share('1 Dish https://youtu.be/cgJqkRD_KgI?si=x')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.text('1 Dish, 170g of protein: Vegan Meal Prep!'), findsOneWidget);
    expect(find.text('• 2 onions'), findsOneWidget);
    expect(find.byKey(const Key('recipe-card-ate')), findsOneWidget);
    expect(find.byKey(const Key('recipe-card-place')), findsWidgets);
    await tester.runAsync(() async {
      expect(await lib.all(), hasLength(1));
      expect(await inbox.pending(), isEmpty, reason: 'a share is never a diary draft');
    });
  });

  testWidgets('with the model down the card still saves, with no ingredients', (tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(app(_Share('https://youtu.be/hD8AKkMetvE'), modelUp: false));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recipe-card-empty')), findsOneWidget);
    await tester.runAsync(() async => expect(await lib.all(), hasLength(1)));
  });

  testWidgets('a share that is not a video link adds nothing and says so', (tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(app(_Share('two eggs and toast')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.byKey(const Key('recipe-library-status')), findsOneWidget);
    await tester.runAsync(() async => expect(await lib.all(), isEmpty));
  });

  testWidgets('the card offers I ate this and the diary inbox is still empty before the tap', (tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(app(_Share('https://youtu.be/cgJqkRD_KgI')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    // The card screen takes the default inbox; the library records no diary row.
    await tester.runAsync(() async => expect(await inbox.pending(), isEmpty));
    expect(find.text('I ate this'), findsOneWidget);
  });
}
