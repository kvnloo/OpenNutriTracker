import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opennutritracker/features/meal_picker/domain/meal_recipe.dart';
import 'package:opennutritracker/features/recipe_library/data/recipe_extractor.dart';
import 'package:opennutritracker/features/recipe_library/data/recipe_library.dart';
import 'package:opennutritracker/features/recipe_library/data/youtube_page_client.dart';
import 'package:opennutritracker/features/recipe_library/domain/recipe_card.dart';
import 'package:opennutritracker/features/recipe_library/domain/shared_link.dart';

const _id = 'cgJqkRD_KgI';

String _page({bool captions = true}) {
  final player = {
    'videoDetails': {
      'title': '1 Dish, 170g of protein: Vegan Meal Prep!',
      'author': 'The Nard Dog Cooks',
      'shortDescription': 'Cheesy Miso Caramelized Onions & Beans {not json}',
    },
    if (captions)
      'captions': {
        'playerCaptionsTracklistRenderer': {
          'captionTracks': [
            {'baseUrl': '/api/timedtext?v=$_id&lang=en'},
          ],
        },
      },
  };
  return '<html><script>var ytInitialPlayerResponse = ${jsonEncode(player)};'
      'var x = 1;</script></html>';
}

String _reply(Object content) => jsonEncode({
  'choices': [
    {
      'message': {'content': content},
    },
  ],
});

const _video = VideoInfo(
  id: _id,
  title: '1 Dish, 170g of protein: Vegan Meal Prep!',
  channel: 'The Nard Dog Cooks',
  description: 'onions and beans',
);

void main() {
  group('SharedLink', () {
    test('both example links, in every shape YouTube shares them', () {
      expect(SharedLink.youtubeId('https://youtu.be/cgJqkRD_KgI'), _id);
      expect(SharedLink.youtubeId('Watch this https://youtu.be/hD8AKkMetvE?si=abc'), 'hD8AKkMetvE');
      expect(SharedLink.youtubeId('https://www.youtube.com/watch?v=cgJqkRD_KgI&t=5'), _id);
      expect(SharedLink.youtubeId('https://m.youtube.com/watch?feature=share&v=cgJqkRD_KgI'), _id);
      expect(SharedLink.youtubeId('https://www.youtube.com/shorts/cgJqkRD_KgI'), _id);
    });
    test('anything else is not a recipe link', () {
      expect(SharedLink.youtubeId('two eggs and toast'), isNull);
      expect(SharedLink.youtubeId('https://example.com/watch?v=cgJqkRD_KgI'), isNull);
      expect(SharedLink.youtubeId('https://youtu.be/short'), isNull);
    });
  });

  group('YoutubePageClient', () {
    test('reads title, channel and description from the page', () {
      final v = YoutubePageClient.parsePage(_id, _page());
      expect((v.title, v.channel), ('1 Dish, 170g of protein: Vegan Meal Prep!', 'The Nard Dog Cooks'));
      expect(v.description, contains('{not json}'));
    });
    test('a page with no details throws a plain message', () {
      expect(() => YoutubePageClient.parsePage(_id, '<html></html>'), throwsA(isA<VideoFetchException>()));
    });
    test('caption track: relative url made absolute; other hosts refused; none is null', () {
      expect(YoutubePageClient.captionTrackUrl(_page()), 'https://www.youtube.com/api/timedtext?v=$_id&lang=en');
      expect(YoutubePageClient.captionTrackUrl(_page(captions: false)), isNull);
      final evil = _page().replaceFirst('/api/timedtext', 'https://evil.example/x');
      expect(YoutubePageClient.captionTrackUrl(evil), isNull);
    });
    test('captions json3 flattens to one line', () {
      final j = jsonEncode({
        'events': [
          {'segs': [{'utf8': 'slice the '}, {'utf8': 'onions\n'}]},
          {'segs': [{'utf8': 'add beans'}]},
        ],
      });
      expect(YoutubePageClient.parseCaptions(j), 'slice the onions add beans');
    });
    test('fetch uses only the watch page and the caption track', () async {
      final seen = <String>[];
      final client = MockClient((req) async {
        seen.add(req.url.toString());
        return req.url.path == '/watch'
            ? http.Response(_page(), 200)
            : http.Response(jsonEncode({'events': [{'segs': [{'utf8': 'caramelize onions'}]}]}), 200);
      });
      final v = await YoutubePageClient(client: client).fetch(_id);
      expect(v.captions, 'caramelize onions');
      expect(seen.map(Uri.parse).map((u) => u.host).toSet(), {'www.youtube.com'});
    });
  });

  group('RecipeExtractor', () {
    final good = _reply(
      '```json\n{"ingredients":["1 can white beans","2 onions","miso"],'
      '"steps":["Caramelise the onions"],"effort_min":40,"active_min":25,'
      '"dishes":1,"health":0.85,"taste":0.8,"comfort":0.6}\n```',
    );

    test('a model reply becomes a scorable card', () {
      final c = RecipeExtractor.parseReply(good, _video, basis: 'captions')!;
      expect(c.ingredients, hasLength(3));
      expect(c.scorable, isTrue);
      expect(c.toMealRecipe()!.id, 'yt-$_id');
      expect(c.draftText, contains('2 onions'));
    });
    test('out-of-range scores are dropped, not clamped', () {
      final c = RecipeExtractor.parseReply(
        _reply('{"ingredients":["beans"],"health":7,"taste":0.5,"comfort":0.5,"effort_min":30}'),
        _video,
        basis: 'description',
      )!;
      expect(c.healthScore, isNull);
      expect(c.scorable, isFalse);
      expect(c.toMealRecipe(), isNull);
    });
    test('no ingredients means no scores: the title alone is not judged', () {
      final c = RecipeExtractor.parseReply(
        _reply('{"ingredients":[],"health":0.9,"taste":0.9,"comfort":0.9,"effort_min":10}'),
        _video,
        basis: 'description',
      )!;
      expect(c.scorable, isFalse);
    });
    test('garbage is null', () {
      expect(RecipeExtractor.parseReply('nope', _video, basis: 'x'), isNull);
      expect(RecipeExtractor.parseReply(_reply('no json here'), _video, basis: 'x'), isNull);
    });
    test('a model on the LAN is called; a public host is refused before any request', () async {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return req.url.path == '/health' ? http.Response('{}', 200) : http.Response(good, 200);
      });
      final ok = await RecipeExtractor(url: 'http://<private:lan-ipv4>:8765', client: client).extract(_video);
      expect(ok.ingredients, isNotEmpty);
      final before = calls;
      final refused = await RecipeExtractor(url: 'https://api.openai.com', client: client).extract(_video);
      expect(calls, before);
      expect(refused.ingredients, isEmpty);
      expect(refused.basis, contains('refused'));
    });
    test('an unreachable model still saves the card, with no invented ingredients', () async {
      final client = MockClient((_) async => throw const SocketException('down'));
      final c = await RecipeExtractor(url: 'http://<private:tailnet-ipv4>:8765', client: client).extract(_video);
      expect(c.title, _video.title);
      expect(c.ingredients, isEmpty);
      expect(c.scorable, isFalse);
      expect(c.basis, contains('not reachable'));
    });
  });

  group('RecipeLibrary', () {
    late Directory tmp;
    late RecipeLibrary lib;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('lib');
      lib = RecipeLibrary(File('${tmp.path}/recipe-library.json'));
    });
    tearDown(() => tmp.delete(recursive: true));

    RecipeCard card(String id, {String channel = 'The Nard Dog Cooks'}) => RecipeCard(
      id: id, url: 'https://www.youtube.com/watch?v=$id', title: 't$id', channel: channel,
      ingredients: const ['beans', 'onion'], steps: const [], added: DateTime(2026, 12, 5), basis: 'captions',
      healthScore: .9, tasteScore: .8, comfortScore: .5, effortMin: 30,
    );

    test('sharing a link twice is one recipe, and it goes nowhere near a diary', () async {
      await lib.add(card(_id));
      await lib.add(card(_id));
      await lib.add(card('hD8AKkMetvE'));
      expect((await lib.all()).map((c) => c.id), ['hD8AKkMetvE', _id]);
      await lib.remove(_id);
      expect(await lib.all(), hasLength(1));
    });
    test('taste profile counts what the library holds', () async {
      final t = TasteProfile.fromCards([card('a'), card('b'), card('c', channel: 'Other')]);
      expect(t.ingredients['beans'], 3);
      expect(t.topChannels(1), ['The Nard Dog Cooks']);
    });
    test('placeAmong ranks the card against the corpus; unscored is null', () {
      const corpus = [
        MealRecipe(id: 'c1', name: 'toast', region: 'x', source: 's', effortMin: 5, activeMin: 5, dishes: 1,
            healthScore: .3, tasteScore: .5, comfortScore: .5, keyIngredients: ['bread'], reason: 'r', comfortSwap: null),
      ];
      final at = RecipeLibrary.placeAmong(card(_id), corpus, lazy: .2, health: .9);
      expect(at, isNotNull);
      expect(at!.rank, 1);
      final bare = RecipeCard(id: 'x', url: 'u', title: 't', channel: '', ingredients: const [], steps: const [],
          added: DateTime(2026), basis: 'title');
      expect(RecipeLibrary.placeAmong(bare, corpus), isNull);
    });
  });
}
