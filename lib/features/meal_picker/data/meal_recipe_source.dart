import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle;
import 'package:opennutritracker/features/meal_picker/domain/meal_recipe.dart';

/// Loads the bundled recipe corpus. No network, no service.
abstract final class MealRecipeSource {
  static const assetPath = 'assets/meal_picker/meal_recipes.json';

  static List<MealRecipe> parse(String json) => (jsonDecode(json) as List)
      .map((e) => MealRecipe.fromJson(e as Map<String, dynamic>))
      .toList(growable: false);

  static Future<List<MealRecipe>> load(AssetBundle bundle) async =>
      parse(await bundle.loadString(assetPath, cache: false));
}
