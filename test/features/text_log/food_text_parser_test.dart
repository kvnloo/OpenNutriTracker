import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/food_photo/domain/kcal_estimator.dart';
import 'package:opennutritracker/features/text_log/domain/food_text_parser.dart';

void main() {
  List<String> names(ParsedMeal m) => m.foods.map((f) => f.item.name).toList();

  test('1. the card example: eggs, toast with butter, half an avocado', () {
    final m = FoodTextParser.parse(
      'two eggs, toast with butter, half an avocado',
    );
    expect(names(m), ['Egg', 'Toast', 'Butter', 'Avocado']);
    expect(m.unread, isEmpty);
    // Two eggs ~100 g, half an avocado ~75 g.
    expect(m.foods[0].item.massG, closeTo(100, 0.01));
    expect(m.foods[3].item.massG, closeTo(75, 0.01));
    expect(m.foods[0].measurement!.kind, MeasurementKind.count);
    // Toast and butter said no amount: guessed, so unmeasured.
    expect(m.foods[1].portionGuessed, isTrue);
    expect(m.foods[2].portionGuessed, isTrue);
    for (final f in m.foods) {
      final r = f.range;
      expect(r.low, lessThan(r.median));
      expect(r.median, lessThan(r.high));
    }
    // ~145 kcal of egg; the median sits near it, the range around it.
    expect(m.foods[0].range.median, inInclusiveRange(130, 165));
  });

  test('2. grams are the tightest: 200g chicken breast and a cup of rice', () {
    final m = FoodTextParser.parse('200g chicken breast and a cup of rice');
    expect(names(m), ['Chicken breast', 'Rice']);
    expect(m.foods[0].item.massG, closeTo(200, 0.01));
    expect(m.foods[0].measurement!.kind, MeasurementKind.grams);
    expect(m.foods[1].measurement!.kind, MeasurementKind.cup);
    final chicken = m.foods[0].range;
    final rice = m.foods[1].range;
    // A scale-grade measurement gives a narrower relative range than a cup.
    expect(chicken.width / chicken.median, lessThan(rice.width / rice.median));
    expect(chicken.median, inInclusiveRange(300, 360));
  });

  test('3. the meal prefix and spoons: "log lunch: ..."', () {
    final m = FoodTextParser.parse(
      'Log lunch: 2 tbsp peanut butter, 2 slices of bread',
    );
    expect(m.meal, 'lunch');
    expect(names(m), ['Peanut butter', 'Bread']);
    expect(m.foods[0].measurement!.kind, MeasurementKind.spoon);
    expect(m.foods[0].item.massG, closeTo(32, 0.01));
    expect(m.foods[1].measurement!.kind, MeasurementKind.count);
    expect(m.foods[1].item.massG, closeTo(60, 0.01));
  });

  test('4. vague amounts stay wide; unknown words are shown, not guessed', () {
    final m = FoodTextParser.parse('some rice and a flurbo');
    expect(names(m), ['Rice']);
    expect(m.unread, ['a flurbo']);
    expect(m.foods.single.portionGuessed, isTrue);
    final r = m.foods.single.range;
    // Unmeasured: the 95% range spans well over a factor of two.
    expect(r.high / r.low, greaterThan(2));
  });

  test('5. mixed units, fractions and a snack prefix', () {
    final m = FoodTextParser.parse(
      'Snack: a handful of almonds, 1/2 cup yogurt, one banana.',
    );
    expect(m.meal, 'snack');
    expect(names(m), ['Almond', 'Yogurt', 'Banana']);
    expect(m.foods[0].measurement!.kind, MeasurementKind.cup);
    expect(m.foods[0].item.massG, closeTo(35.75, 0.01));
    expect(m.foods[1].item.massG, closeTo(122.5, 0.01));
    expect(m.foods[2].item.massG, closeTo(118, 0.01));
    // The whole meal comes from the same estimator as the photo card, and
    // it can name the next best measurement.
    final e = m.estimator;
    expect(e.range.low, lessThan(e.range.high));
    expect(e.items, hasLength(3));
  });

  test('empty and nonsense input draft nothing', () {
    expect(FoodTextParser.parse('   ').foods, isEmpty);
    final m = FoodTextParser.parse('hello there');
    expect(m.foods, isEmpty);
    expect(m.unread, ['hello there']);
  });
}
