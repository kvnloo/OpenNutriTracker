import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:opennutritracker/features/food_photo/data/food_vision_client.dart';
import 'package:opennutritracker/features/food_photo/domain/local_endpoint_policy.dart';
import 'package:opennutritracker/features/recipe_library/data/youtube_page_client.dart';
import 'package:opennutritracker/features/recipe_library/domain/recipe_card.dart';
import 'package:opennutritracker/features/recipe_library/domain/shared_link.dart';

/// Turns a video's words into a recipe card with a local model.
///
/// The default seat is the model already serving food photos: Gemma 4 E4B on
/// the Studio over MLX, reached through [LocalEndpointPolicy] (this device,
/// the LAN or the tailnet, never a public host). No hosted model, no Codex.
/// The description and captions are public text, but the card and the
/// library are Kevin's taste data, so they too stay on his machines.
///
/// When the model is not reachable the card still saves, with the title and
/// no ingredients, and says so. It never fills ingredients from guesswork.
class RecipeExtractor {
  final Uri base;
  final http.Client _http;

  RecipeExtractor({String? url, http.Client? client})
    : base = Uri.parse(url ?? StudioMlxVisionClient.defaultUrl),
      _http = client ?? http.Client();

  static const prompt =
      'You read a cooking video\'s title, description and captions and write '
      'its recipe. Reply with JSON only: {"ingredients":["1 can white beans"],'
      '"steps":["Caramelise the onions"],"effort_min":40,"active_min":25,'
      '"dishes":1,"health":0.8,"taste":0.8,"comfort":0.5}. Use only what the '
      'text says; if it lists no ingredients, return an empty list. health, '
      'taste and comfort run 0 to 1 and describe the food, not a person. '
      'effort_min is total minutes, active_min is hands-on minutes.';

  Future<RecipeCard> extract(VideoInfo v, {DateTime? now}) async {
    final added = now ?? DateTime.now();
    final url = SharedLink.watchUrl(v.id);
    RecipeCard bare(String basis) => RecipeCard(
      id: v.id,
      url: url,
      title: v.title,
      channel: v.channel,
      ingredients: const [],
      steps: const [],
      added: added,
      basis: basis,
    );
    if (!LocalEndpointPolicy.isLocal(base)) return bare('title only: model address refused');
    final text = [
      'Title: ${v.title}',
      'Channel: ${v.channel}',
      'Description:\n${_cap(v.description, 4000)}',
      if (v.captions.isNotEmpty) 'Captions:\n${_cap(v.captions, 9000)}',
    ].join('\n\n');
    final String reply;
    try {
      final res = await _http
          .post(
            base.resolve('/v1/chat/completions'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({
              'model': await _loadedModel(),
              'max_tokens': 900,
              'temperature': 0.1,
              'messages': [
                {'role': 'system', 'content': prompt},
                {'role': 'user', 'content': text},
              ],
            }),
          )
          .timeout(const Duration(seconds: 120));
      if (res.statusCode != 200) return bare('title only: model answered ${res.statusCode}');
      reply = utf8.decode(res.bodyBytes);
    } catch (_) {
      return bare('title only: model on ${base.host} not reachable');
    }
    final basis = v.captions.isNotEmpty ? 'captions' : 'description';
    return parseReply(reply, v, basis: basis, now: added) ?? bare('title only: model reply unreadable');
  }

  Future<String> _loadedModel() async {
    try {
      final res = await _http
          .get(base.resolve('/health'))
          .timeout(const Duration(seconds: 10));
      final name = (jsonDecode(res.body) as Map)['loaded_model'];
      if (name is String && name.isNotEmpty) return name;
    } catch (_) {}
    return StudioMlxVisionClient.modelId;
  }

  static String _cap(String s, int n) => s.length <= n ? s : s.substring(0, n);

  /// Reads a chat-completion body into a card, tolerating fences and prose
  /// around the JSON. Out-of-range numbers are dropped, not clamped: a score
  /// the model got wrong is unknown, not a different score.
  static RecipeCard? parseReply(
    String completionBody,
    VideoInfo v, {
    required String basis,
    DateTime? now,
  }) {
    try {
      final outer = jsonDecode(completionBody) as Map<String, dynamic>;
      final content = (outer['choices'] as List).first['message']['content'];
      final text = content as String;
      final start = text.indexOf('{');
      final end = text.lastIndexOf('}');
      if (start < 0 || end <= start) return null;
      final m = jsonDecode(text.substring(start, end + 1)) as Map;
      List<String> list(Object? x, int max) => x is List
          ? x
                .whereType<String>()
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty && s.length <= 300)
                .take(max)
                .toList()
          : const [];
      double? unit(Object? x) => x is num && x >= 0 && x <= 1 ? x.toDouble() : null;
      int? mins(Object? x) => x is num && x >= 0 && x <= 1440 ? x.round() : null;
      final ingredients = list(m['ingredients'], 40);
      final steps = list(m['steps'], 30);
      final judged = ingredients.isNotEmpty;
      return RecipeCard(
        id: v.id,
        url: SharedLink.watchUrl(v.id),
        title: v.title,
        channel: v.channel,
        ingredients: ingredients,
        steps: steps,
        added: now ?? DateTime.now(),
        basis: basis,
        // Scores from a reply that found no ingredients would be about the title alone.
        healthScore: judged ? unit(m['health']) : null,
        tasteScore: judged ? unit(m['taste']) : null,
        comfortScore: judged ? unit(m['comfort']) : null,
        effortMin: judged ? mins(m['effort_min']) : null,
        activeMin: judged ? mins(m['active_min']) : null,
        dishes: judged && m['dishes'] is num ? (m['dishes'] as num).round() : null,
      );
    } on Object {
      return null;
    }
  }
}
