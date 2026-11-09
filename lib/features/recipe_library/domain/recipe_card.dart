import 'package:opennutritracker/features/meal_picker/domain/meal_recipe.dart';

/// A recipe taken from a shared video. It lives in the recipe library, never
/// in the diary: it reaches the diary only through "I ate this", which makes
/// a draft that Kevin confirms. It carries no energy figure, because neither
/// a description nor a model reading it can know what Kevin's plate held.
class RecipeCard {
  final String id; // the video id
  final String url;
  final String title;
  final String channel;
  final List<String> ingredients;
  final List<String> steps;

  /// 0..1 judgements of the food, from the local model; null when it could
  /// not read enough to judge. Never a statement about a person.
  final double? healthScore;
  final double? tasteScore;
  final double? comfortScore;
  final int? effortMin;
  final int? activeMin;
  final int? dishes;
  final DateTime added;

  /// What the card was read from: description, captions, or just the title.
  final String basis;

  const RecipeCard({
    required this.id,
    required this.url,
    required this.title,
    required this.channel,
    required this.ingredients,
    required this.steps,
    required this.added,
    required this.basis,
    this.healthScore,
    this.tasteScore,
    this.comfortScore,
    this.effortMin,
    this.activeMin,
    this.dishes,
  });

  /// True when the card holds enough to be scored by the meal picker.
  bool get scorable =>
      healthScore != null &&
      tasteScore != null &&
      comfortScore != null &&
      effortMin != null;

  /// The picker's recipe shape, or null when the model could not judge it.
  MealRecipe? toMealRecipe() => !scorable
      ? null
      : MealRecipe(
          id: 'yt-$id',
          name: title,
          region: 'shared',
          source: url,
          effortMin: effortMin!,
          activeMin: activeMin ?? effortMin!,
          dishes: dishes ?? 1,
          healthScore: healthScore!,
          tasteScore: tasteScore!,
          comfortScore: comfortScore!,
          keyIngredients: ingredients.take(5).toList(),
          reason: 'from $channel',
          comfortSwap: null,
        );

  /// The words "I ate this" hands to the draft: what the dish is, in the
  /// plain form the on-device parser reads. Ingredients are what the recipe
  /// uses, not what was eaten; Kevin edits quantities on the confirm screen.
  String get draftText => ingredients.isEmpty
      ? title
      // ';' not ':' so the parser splits the title off; with ':' the first
      // ingredient was glued to the title and silently dropped from the range.
      : '$title; ${ingredients.take(8).join(', ')}';

  Map<String, Object?> toJson() => {
    'id': id,
    'url': url,
    'title': title,
    'channel': channel,
    'ingredients': ingredients,
    'steps': steps,
    'basis': basis,
    'added': added.toIso8601String(),
    if (healthScore != null) 'health_score': healthScore,
    if (tasteScore != null) 'taste_score': tasteScore,
    if (comfortScore != null) 'comfort_score': comfortScore,
    if (effortMin != null) 'effort_min': effortMin,
    if (activeMin != null) 'active_min': activeMin,
    if (dishes != null) 'dishes': dishes,
  };

  static RecipeCard? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], url = raw['url'], title = raw['title'];
    if (id is! String || url is! String || title is! String) return null;
    List<String> strings(Object? v) =>
        v is List ? v.whereType<String>().toList() : const [];
    double? unit(Object? v) =>
        v is num && v >= 0 && v <= 1 ? v.toDouble() : null;
    int? minutes(Object? v) =>
        v is num && v >= 0 && v <= 1440 ? v.round() : null;
    return RecipeCard(
      id: id,
      url: url,
      title: title,
      channel: raw['channel'] is String ? raw['channel'] as String : '',
      ingredients: strings(raw['ingredients']),
      steps: strings(raw['steps']),
      basis: raw['basis'] is String ? raw['basis'] as String : 'title',
      added: DateTime.tryParse('${raw['added']}') ?? DateTime.now(),
      healthScore: unit(raw['health_score']),
      tasteScore: unit(raw['taste_score']),
      comfortScore: unit(raw['comfort_score']),
      effortMin: minutes(raw['effort_min']),
      activeMin: minutes(raw['active_min']),
      dishes: raw['dishes'] is num ? (raw['dishes'] as num).round() : null,
    );
  }
}
