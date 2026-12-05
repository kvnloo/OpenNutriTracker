import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/meal_picker/data/meal_recipe_source.dart';
import 'package:opennutritracker/features/meal_picker/domain/meal_recipe.dart';
import 'package:opennutritracker/features/meal_picker/domain/meal_scorer.dart';

/// Parity with `bin/meal-pick` in kvnloo/limitless (meal engine v0): the
/// expected lists were printed by the Python scorer for the same sliders.
void main() {
  late List<MealRecipe> recipes;

  setUpAll(() {
    recipes = MealRecipeSource.parse(
      File(MealRecipeSource.assetPath).readAsStringSync(),
    );
  });

  List<String> top(double lazy, double health, double comfort) =>
      MealScorer.rank(
        recipes,
        lazy: lazy,
        health: health,
        comfort: comfort,
      ).take(5).map((m) => m.recipe.name).toList();

  test('corpus has the 25 sourced recipes', () {
    expect(recipes, hasLength(25));
    expect(recipes.every((r) => r.source.startsWith('http')), isTrue);
  });

  test('effort budget matches the Python scorer', () {
    expect(MealScorer.effortBudget(0.9), 13);
    expect(MealScorer.effortBudget(0.1), 54);
    expect(MealScorer.effortBudget(0.5), 34);
  });

  test('lazy, cook-healthy and comfort settings match Python top five', () {
    expect(top(0.9, 0.5, 0.3), [
      'Black bean tacos with lime cashew crema',
      'Shortcut Nicoyan squash and black bean bowl',
      'Basil spinach and white bean skillet',
      'Nutty berry pudding',
      'Ginger miso tofu cup',
    ]);
    expect(top(0.1, 0.95, 0.2), [
      'Super Veggie lentil bowl',
      'Sardinian three-bean minestrone',
      'Ikarian lentil, barley and greens bowl',
      'Black lentil, olive and carrot salad',
      'Ikarian fennel and black-eyed pea stew',
    ]);
    expect(top(0.5, 0.7, 0.9), [
      'Potato leek and white bean soup',
      'Black bean tacos with lime cashew crema',
      'Nicoyan-style squash and navy bean soup',
      'Sweet potato and black bean burgers',
      'Creamy white bean and cashew pasta',
    ]);
  });

  test('the three settings give three different lists', () {
    final lists = {
      top(0.9, 0.5, 0.3).join('|'),
      top(0.1, 0.95, 0.2).join('|'),
      top(0.5, 0.7, 0.9).join('|'),
    };
    expect(lists, hasLength(3));
  });

  test('comfort mode only lists meals that carry a healthier swap', () {
    for (final m in MealScorer.rank(
      recipes,
      lazy: 0.5,
      health: 0.7,
      comfort: 0.9,
    )) {
      expect(m.recipe.comfortSwap, isNotNull);
      expect(m.reason, contains('swap:'));
    }
  });
}
