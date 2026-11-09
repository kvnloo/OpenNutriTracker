import 'dart:convert';

/// One draft meal waiting for Kevin's tap. The same small contract is what
/// z0live (and later Hermes and the share sheet) drops into the app's
/// inbox: raw words, an optional meal, a source. It carries no kcal; the
/// app parses the words itself, on the phone, when Kevin opens the draft.
///
/// ```json
/// {"v":1,"id":"20261205T181500-ab12","source":"z0live",
///  "text":"two eggs, toast with butter","meal":"lunch",
///  "created":"2026-12-05T18:15:00-06:00","status":"draft"}
/// ```
class MealDraft {
  static const version = 1;
  static const meals = {'breakfast', 'lunch', 'dinner', 'snack'};

  final String id;
  final String source;
  final String text;
  final String? meal;
  final DateTime? created;

  const MealDraft({
    required this.id,
    required this.source,
    required this.text,
    this.meal,
    this.created,
  });

  /// Null for anything that is not a valid draft: a wrong version, no
  /// words, an id that could escape the inbox folder, or a status other
  /// than "draft". A confirmed or unknown file is never shown as a draft.
  static MealDraft? tryParse(String json) {
    try {
      final m = jsonDecode(json);
      if (m is! Map) return null;
      if (m['v'] != version) return null;
      if (m['status'] != 'draft') return null;
      final id = m['id'];
      final text = m['text'];
      if (id is! String || !RegExp(r'^[A-Za-z0-9._-]{1,64}$').hasMatch(id)) {
        return null;
      }
      if (text is! String || text.trim().isEmpty || text.length > 2000) {
        return null;
      }
      final meal = m['meal'];
      return MealDraft(
        id: id,
        source: m['source'] is String ? m['source'] as String : 'unknown',
        text: text.trim(),
        meal: meal is String && meals.contains(meal.toLowerCase())
            ? meal.toLowerCase()
            : null,
        created: m['created'] is String
            ? DateTime.tryParse(m['created'] as String)
            : null,
      );
    } on FormatException {
      return null;
    }
  }
}
