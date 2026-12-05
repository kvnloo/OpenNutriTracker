import 'package:equatable/equatable.dart';

/// One recipe from the bundled meal-picker corpus.
///
/// The corpus is a byte-for-byte copy of `limitless/meal_recipes.json` from
/// kvnloo/limitless (meal engine v0). Scores describe the food, never a person.
class MealRecipe extends Equatable {
  final String id;
  final String name;
  final String region;
  final String source;
  final int effortMin;
  final int activeMin;
  final int dishes;
  final double healthScore;
  final double tasteScore;
  final double comfortScore;
  final List<String> keyIngredients;
  final String reason;
  final String? comfortSwap;
  final bool makeAhead;

  const MealRecipe({
    required this.id,
    required this.name,
    required this.region,
    required this.source,
    required this.effortMin,
    required this.activeMin,
    required this.dishes,
    required this.healthScore,
    required this.tasteScore,
    required this.comfortScore,
    required this.keyIngredients,
    required this.reason,
    required this.comfortSwap,
    this.makeAhead = false,
  });

  factory MealRecipe.fromJson(Map<String, dynamic> json) => MealRecipe(
    id: json['id'] as String,
    name: json['name'] as String,
    region: json['region'] as String,
    source: json['source'] as String,
    effortMin: json['effort_min'] as int,
    activeMin: json['active_min'] as int,
    dishes: json['dishes'] as int,
    healthScore: (json['health_score'] as num).toDouble(),
    tasteScore: (json['taste_score'] as num).toDouble(),
    comfortScore: (json['comfort_score'] as num).toDouble(),
    keyIngredients: List<String>.from(json['key_ingredients'] as List),
    reason: json['reason'] as String,
    comfortSwap: json['comfort_swap'] as String?,
    makeAhead: json['make_ahead'] == true,
  );

  @override
  List<Object?> get props => [id];
}

/// A recipe placed by the scorer, with the one-line reason shown on the card.
class RankedMeal extends Equatable {
  final MealRecipe recipe;
  final double score;
  final String reason;

  const RankedMeal(this.recipe, this.score, this.reason);

  @override
  List<Object?> get props => [recipe, score, reason];
}
