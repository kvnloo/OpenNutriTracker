import 'dart:convert';
import 'dart:io';

import 'package:opennutritracker/features/meal_picker/domain/meal_recipe.dart';
import 'package:opennutritracker/features/meal_picker/domain/meal_scorer.dart';
import 'package:opennutritracker/features/recipe_library/domain/recipe_card.dart';
// ignore: depend_on_referenced_packages
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Recipes Kevin has shared, as one JSON file in the app's own storage
/// (`recipe-library.json`). Plain file, no service. Nothing here touches the
/// diary: "I ate this" is the only way out of the library, and it makes a
/// draft (see `DraftInbox`) that still waits for his tap.
class RecipeLibrary {
  final File file;
  RecipeLibrary(this.file);

  static Future<RecipeLibrary> open() async {
    final base = await getApplicationDocumentsDirectory();
    return RecipeLibrary(File(p.join(base.path, 'recipe-library.json')));
  }

  Future<List<RecipeCard>> all() async {
    if (!await file.exists()) return const [];
    try {
      final raw = jsonDecode(await file.readAsString());
      if (raw is! List) return const [];
      return [
        for (final r in raw) ?RecipeCard.tryFromJson(r),
      ];
    } on FormatException {
      return const [];
    } on FileSystemException {
      return const [];
    }
  }

  /// Adds [card], replacing an earlier card for the same video (sharing a
  /// link twice is one recipe).
  Future<void> add(RecipeCard card) async {
    final cards = [
      card,
      for (final c in await all())
        if (c.id != card.id) c,
    ];
    final tmp = File('${file.path}.new');
    await file.parent.create(recursive: true);
    await tmp.writeAsString(
      jsonEncode([for (final c in cards) c.toJson()]),
      flush: true,
    );
    await tmp.rename(file.path);
  }

  Future<void> remove(String id) async {
    final cards = [
      for (final c in await all())
        if (c.id != id) c,
    ];
    await file.writeAsString(jsonEncode([for (final c in cards) c.toJson()]));
  }

  /// Where [card] would place among the bundled corpus for the given
  /// sliders: its 1-based rank and the list size. Null when the card could
  /// not be scored, or the sliders rule it out (too much effort for the
  /// laziness setting, say): not placed is not the same as placed last.
  static ({int rank, int of})? placeAmong(
    RecipeCard card,
    List<MealRecipe> corpus, {
    double lazy = MealScorer.defaultLazy,
    double health = MealScorer.defaultHealth,
    double comfort = MealScorer.defaultComfort,
  }) {
    final r = card.toMealRecipe();
    if (r == null) return null;
    final ranked = MealScorer.rank(
      [...corpus, r],
      lazy: lazy,
      health: health,
      comfort: comfort,
      includeMakeAhead: true,
    );
    final i = ranked.indexWhere((m) => m.recipe.id == r.id);
    return i < 0 ? null : (rank: i + 1, of: ranked.length);
  }
}

/// What the library says Kevin likes to cook: counts only, derived from the
/// cards, nothing stored separately. This is the personalisation input from
/// shared videos (the picker can read it; wiring it into the ranking is the
/// next step and is deliberately not done here).
class TasteProfile {
  final Map<String, int> ingredients;
  final Map<String, int> channels;
  const TasteProfile(this.ingredients, this.channels);

  factory TasteProfile.fromCards(List<RecipeCard> cards) {
    final ing = <String, int>{}, ch = <String, int>{};
    for (final c in cards) {
      if (c.channel.isNotEmpty) ch[c.channel] = (ch[c.channel] ?? 0) + 1;
      for (final i in c.ingredients.toSet()) {
        final k = i.toLowerCase();
        ing[k] = (ing[k] ?? 0) + 1;
      }
    }
    return TasteProfile(ing, ch);
  }

  List<String> topChannels([int n = 3]) =>
      (channels.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .take(n)
          .map((e) => e.key)
          .toList();
}
