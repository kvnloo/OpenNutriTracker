import 'dart:math' as math;

import 'package:opennutritracker/features/meal_picker/domain/meal_recipe.dart';

/// Dart port of `limitless/meal_pick.py` `rank()` (meal engine v0).
///
/// Deterministic and offline: the same sliders always give the same list.
/// All three sliders run 0..1. [lazy] 1 = least effort, [health] 1 = food
/// pattern only, [comfort] 1 = comfort food (only healthy swaps qualify).
abstract final class MealScorer {
  static const double comfortMode = 0.70;
  static const double defaultLazy = 0.50;
  static const double defaultHealth = 0.70;
  static const double defaultComfort = 0.35;

  /// Minutes the laziness slider allows: 60 at 0, 8 at 1.
  static int effortBudget(double lazy) => 8 + (52 * (1 - lazy)).floor();

  static List<RankedMeal> rank(
    List<MealRecipe> recipes, {
    required double lazy,
    required double health,
    required double comfort,
    List<MealRecipe> recent = const [],
    bool includeMakeAhead = false,
  }) {
    final regions = <String, int>{};
    final ingredients = <String, int>{};
    for (final r in recent) {
      regions[r.region] = (regions[r.region] ?? 0) + 1;
      for (final i in r.keyIngredients.toSet()) {
        ingredients[i] = (ingredients[i] ?? 0) + 1;
      }
    }

    final ranked = <RankedMeal>[];
    for (final r in recipes) {
      if (r.effortMin > effortBudget(lazy) ||
          (r.makeAhead && !includeMakeAhead)) {
        continue;
      }
      if (comfort >= comfortMode &&
          (r.comfortSwap == null || r.healthScore < .65)) {
        continue;
      }
      final taste = (1 - comfort) * r.tasteScore + comfort * r.comfortScore;
      final regionHits = regions[r.region] ?? 0;
      final ingredientHits = r.keyIngredients.fold<int>(
        0,
        (sum, i) => sum + (ingredients[i] ?? 0),
      );
      final penalty =
          math.min(.12, .035 * regionHits) +
          math.min(.14, .018 * ingredientHits);
      final score = health * r.healthScore + (1 - health) * taste - penalty;
      // One line on the card: the reason, or the healthier swap in comfort mode.
      var reason = r.reason;
      if (comfort >= comfortMode) reason = 'swap: ${r.comfortSwap}';
      if (penalty > 0) reason += ' (downranked: recent)';
      ranked.add(RankedMeal(r, score, reason));
    }
    ranked.sort((a, b) {
      final byScore = _round10(b.score).compareTo(_round10(a.score));
      if (byScore != 0) return byScore;
      final byEffort = a.recipe.effortMin.compareTo(b.recipe.effortMin);
      if (byEffort != 0) return byEffort;
      return a.recipe.id.compareTo(b.recipe.id);
    });
    return ranked;
  }

  static double _round10(double v) => (v * 1e10).roundToDouble() / 1e10;
}
