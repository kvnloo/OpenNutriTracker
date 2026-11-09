import 'dart:convert';

/// One draft waiting for Kevin's tap. This is the single intake contract:
/// the app, the share sheet, Hermes, z0live and z0code all write the same
/// small JSON file into the app's inbox, and only a tap turns it into a diary
/// row. It carries words, a source and optionally a photo reference and a
/// kcal range; the app parses the words itself, on the phone.
///
/// ```json
/// {"v":2,"id":"20261205T181500-ab12","source":"hermes","sources":["hermes"],
///  "kind":"meal","text":"two eggs, toast with butter","key":"2 butter egg toast",
///  "meal":"lunch","created":"2026-12-05T18:15:00-06:00","status":"draft"}
/// ```
///
/// Version 1 files (z0live's first release: no kind, key, sources, photo or
/// kcal) are valid and read as version 2 with the defaults.
class MealDraft {
  static const version = 2;
  static const acceptedVersions = {1, 2};
  static const meals = {'breakfast', 'lunch', 'dinner', 'snack'};
  static const kinds = {'meal', 'recipe_link'};

  /// The same meal from two entry points inside this window is one draft.
  static const dedupeWindow = Duration(hours: 12);

  final String id;
  final String source;
  final List<String> sources;
  final String kind;
  final String text;
  final String? meal;
  final DateTime? created;
  final String? photo;
  final int? kcalLow;
  final int? kcalHigh;
  final String? url;

  const MealDraft({
    required this.id,
    required this.source,
    required this.text,
    this.sources = const [],
    this.kind = 'meal',
    this.meal,
    this.created,
    this.photo,
    this.kcalLow,
    this.kcalHigh,
    this.url,
  });

  /// Where it came from, for the card: every source that sent this meal.
  List<String> get allSources => sources.isEmpty ? [source] : sources;

  /// The dedupe key. Mirrors `limitless/meal_intake.py` `norm_key`; both are
  /// tested against the same vectors (`intake_keys.json`).
  static String normKey(String text) {
    const stop = {
      'a', 'an', 'the', 'and', 'with', 'of', 'some', 'i', 'my', 'for', 'log',
      'add', 'ate', 'had', 'have', 'having', 'eat', 'eating', 'plus', 'then',
      'also', 'breakfast', 'lunch', 'dinner', 'snack', 'meal', 'today',
      'just', 'about', //
    };
    const numbers = {
      'one': '1', 'two': '2', 'three': '3', 'four': '4', 'five': '5',
      'six': '6', 'seven': '7', 'eight': '8', 'nine': '9', 'ten': '10',
      'eleven': '11', 'twelve': '12', 'dozen': '12', //
    };
    final out = <String>{};
    for (final m in RegExp(r'[a-z0-9]+').allMatches(text.toLowerCase())) {
      var w = m.group(0)!;
      if (stop.contains(w)) continue;
      w = numbers[w] ?? w;
      if (w.length > 3 && w.endsWith('s') && !w.endsWith('ss')) {
        w = w.substring(0, w.length - 1);
      }
      out.add(w);
    }
    final sorted = out.toList()..sort();
    final key = sorted.join(' ');
    return key.length > 200 ? key.substring(0, 200) : key;
  }

  String get key => normKey(text);

  /// Null for anything that is not a valid draft: an unknown version, no
  /// words, an id that could escape the inbox folder, a status other than
  /// "draft", or a kcal range that is not a range. A confirmed or unknown
  /// file is never shown as a draft.
  static MealDraft? tryParse(String json) {
    try {
      final m = jsonDecode(json);
      if (m is! Map) return null;
      if (!acceptedVersions.contains(m['v'])) return null;
      if (m['status'] != 'draft') return null;
      final id = m['id'];
      final text = m['text'];
      if (id is! String || !RegExp(r'^[A-Za-z0-9._-]{1,64}$').hasMatch(id)) {
        return null;
      }
      if (text is! String || text.trim().isEmpty || text.length > 2000) {
        return null;
      }
      final lo = m['kcal_lo'];
      final hi = m['kcal_hi'];
      if ((lo == null) != (hi == null)) return null;
      if (lo != null) {
        if (lo is! num || hi is! num || lo < 0 || lo > hi) return null;
      }
      final meal = m['meal'];
      final kind = m['kind'];
      final srcs = m['sources'];
      final url = m['url'];
      final photo = m['photo'];
      return MealDraft(
        id: id,
        source: m['source'] is String ? m['source'] as String : 'unknown',
        sources: srcs is List
            ? srcs.whereType<String>().take(8).toList()
            : const [],
        kind: kind is String && kinds.contains(kind) ? kind : 'meal',
        text: text.trim(),
        meal: meal is String && meals.contains(meal.toLowerCase())
            ? meal.toLowerCase()
            : null,
        created: m['created'] is String
            ? DateTime.tryParse(m['created'] as String)
            : null,
        photo: photo is String && photo.length <= 300 ? photo : null,
        kcalLow: (lo as num?)?.round(),
        kcalHigh: (hi as num?)?.round(),
        url: url is String && RegExp(r'^https?://\S{1,500}$').hasMatch(url)
            ? url
            : null,
      );
    } on FormatException {
      return null;
    }
  }

  Map<String, Object?> toJson() => {
    'v': version,
    'id': id,
    'source': source,
    'sources': allSources,
    'kind': kind,
    'text': text,
    'key': key,
    if (meal != null) 'meal': meal,
    'created': (created ?? DateTime.now()).toIso8601String(),
    'status': 'draft',
    if (photo != null) 'photo': photo,
    if (kcalLow != null) 'kcal_lo': kcalLow,
    if (kcalHigh != null) 'kcal_hi': kcalHigh,
    if (url != null) 'url': url,
  };

  MealDraft withSources(List<String> more) => MealDraft(
    id: id,
    source: source,
    sources: more,
    kind: kind,
    text: text,
    meal: meal,
    created: created,
    photo: photo,
    kcalLow: kcalLow,
    kcalHigh: kcalHigh,
    url: url,
  );
}
