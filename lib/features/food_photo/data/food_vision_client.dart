import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:opennutritracker/features/food_photo/domain/kcal_estimator.dart';
import 'package:opennutritracker/features/food_photo/domain/local_endpoint_policy.dart';
import 'package:opennutritracker/features/food_photo/domain/typical_density.dart';

/// Reads a meal photo into items with mass and energy-density beliefs.
abstract class FoodVisionClient {
  /// Plain words for the screen: which model reads the photo and where.
  String get where;

  Future<List<FoodItemEstimate>> analyse(Uint8List jpeg);
}

class FoodVisionException implements Exception {
  final String message;
  const FoodVisionException(this.message);
  @override
  String toString() => message;
}

/// A vision model served on Kevin's Studio with MLX (mlx-vlm, OpenAI-style
/// chat endpoint). The photo goes to that machine only, never to a hosted
/// model; [LocalEndpointPolicy] refuses any public address.
class StudioMlxVisionClient implements FoodVisionClient {
  static const defaultUrl = String.fromEnvironment(
    'FOOD_VISION_URL',
    defaultValue: 'http://<private:tailnet-ipv4>:8765',
  );
  static const modelId = 'mlx-community/gemma-4-e4b-it-4bit';

  final Uri base;
  final http.Client _http;

  StudioMlxVisionClient({String? url, http.Client? client})
    : base = Uri.parse(url ?? defaultUrl),
      _http = client ?? http.Client();

  @override
  String get where =>
      'Gemma 4 E4B (MLX) on your Studio. The photo is not sent to any hosted model.';

  static const prompt =
      'You estimate the food on a plate from a photo. Reply with JSON only: '
      '{"items":[{"name":"rice","grams":200,"kcal_per_g":1.3,'
      '"grams_per_piece":null,"grams_per_cup":180}]}. '
      'List each distinct food. grams is your best guess of its mass. '
      'kcal_per_g is its energy density as served and must be a number for '
      'every item (rice is about 1.3, chicken about 1.9, vegetables 0.2 to '
      '0.5). grams_per_piece and grams_per_cup may be null.';

  @override
  Future<List<FoodItemEstimate>> analyse(Uint8List jpeg) async {
    if (!LocalEndpointPolicy.isLocal(base)) {
      throw const FoodVisionException(
        'Refused: that address is not on this device, your network or your '
        'tailnet. Food photos stay local.',
      );
    }
    final body = jsonEncode({
      'model': await _loadedModel(),
      'max_tokens': 600,
      'temperature': 0.1,
      'messages': [
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': prompt},
            {
              'type': 'image_url',
              'image_url': {
                'url': 'data:image/jpeg;base64,${base64Encode(jpeg)}',
              },
            },
          ],
        },
      ],
    });
    final http.Response res;
    try {
      res = await _http
          .post(
            base.resolve('/v1/chat/completions'),
            headers: {'content-type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 120));
    } catch (_) {
      throw FoodVisionException(
        'Could not reach the vision model at ${base.host}. Is it running?',
      );
    }
    if (res.statusCode != 200) {
      throw FoodVisionException('Vision model answered ${res.statusCode}.');
    }
    final items = parseReply(utf8.decode(res.bodyBytes));
    if (items.isEmpty) {
      throw const FoodVisionException('No food recognised in that photo.');
    }
    return items;
  }

  /// The server answers only for the model it has loaded, and names it by
  /// whatever it was started with (a repo id or a snapshot path), so ask it.
  Future<String> _loadedModel() async {
    try {
      final res = await _http
          .get(base.resolve('/health'))
          .timeout(const Duration(seconds: 10));
      final name = (jsonDecode(res.body) as Map)['loaded_model'];
      if (name is String && name.isNotEmpty) return name;
    } catch (_) {}
    return modelId;
  }

  /// Pulls the items out of a chat-completion body. Tolerates code fences
  /// and prose around the JSON; drops items it cannot use rather than
  /// inventing numbers for them.
  static List<FoodItemEstimate> parseReply(String completionBody) {
    try {
      final outer = jsonDecode(completionBody) as Map<String, dynamic>;
      final text =
          ((outer['choices'] as List).first['message']['content']) as String;
      final start = text.indexOf('{');
      final end = text.lastIndexOf('}');
      if (start < 0 || end <= start) return const [];
      final inner =
          jsonDecode(text.substring(start, end + 1)) as Map<String, dynamic>;
      final out = <FoodItemEstimate>[];
      for (final raw in (inner['items'] as List)) {
        final m = raw as Map<String, dynamic>;
        final name = (m['name'] as String?)?.trim() ?? '';
        final grams = (m['grams'] as num?)?.toDouble();
        final modelDensity = (m['kcal_per_g'] as num?)?.toDouble();
        final fromTable = modelDensity == null
            ? TypicalDensity.lookup(name)
            : null;
        final density = modelDensity ?? fromTable;
        if (name.isEmpty ||
            grams == null ||
            density == null ||
            grams <= 0 ||
            density <= 0 ||
            density > 9.5) {
          continue;
        }
        out.add(
          FoodItemEstimate(
            name: name,
            massG: grams,
            kcalPerG: density,
            // A table value is a typical figure, not a reading of this plate.
            densitySigma: fromTable != null ? 0.25 : 0.20,
            gramsPerCount: _pos(m['grams_per_piece']),
            gramsPerCup: _pos(m['grams_per_cup']) ?? 200,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static double? _pos(Object? v) => v is num && v > 0 ? v.toDouble() : null;
}
