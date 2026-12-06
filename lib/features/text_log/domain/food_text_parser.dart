import 'package:opennutritracker/features/food_photo/domain/kcal_estimator.dart';
import 'package:opennutritracker/features/food_photo/domain/typical_density.dart';

/// One food of a typed or spoken sentence, as a draft: nothing is logged
/// from it until Kevin confirms.
class ParsedFood {
  /// The words this item was read from ("half an avocado").
  final String source;

  /// Mass and energy-density beliefs, the same shape the photo card uses.
  final FoodItemEstimate item;

  /// How the amount was pinned down, or null when the sentence gave none
  /// and one serving was guessed.
  final Measurement? measurement;

  const ParsedFood({
    required this.source,
    required this.item,
    required this.measurement,
  });

  bool get portionGuessed => measurement == null;

  /// This item alone: its own median and 95% range.
  KcalRange get range => KcalEstimator([
    item,
  ], measurements: measurement == null ? const {} : {0: measurement!}).range;
}

/// The result of reading one sentence.
class ParsedMeal {
  /// breakfast, lunch, dinner or snack when the sentence said so.
  final String? meal;
  final List<ParsedFood> foods;

  /// Pieces of the sentence that named no food the parser knows. They are
  /// shown, never guessed at.
  final List<String> unread;

  const ParsedMeal({
    required this.meal,
    required this.foods,
    required this.unread,
  });

  /// The whole meal as one estimator, so its range and "weigh this next"
  /// hint come from the same model as a photo.
  KcalEstimator get estimator => KcalEstimator(
    [for (final f in foods) f.item],
    measurements: {
      for (var i = 0; i < foods.length; i++)
        if (foods[i].measurement != null) i: foods[i].measurement!,
    },
  );
}

class _Food {
  final double kcalPerG;
  final double? pieceG;
  final double cupG;
  final double spoonG; // one tablespoon
  final double? sideG; // the amount when it is only "with X"
  const _Food(
    this.kcalPerG, {
    this.pieceG,
    this.cupG = 200,
    this.spoonG = 12,
    this.sideG,
  });
}

/// Reads a formless sentence into draft items. Runs entirely on the device:
/// no network, no model, so the words never leave the phone.
///
/// "two eggs, toast with butter, half an avocado" becomes eggs, toast,
/// butter and avocado. Each amount is read as the closest measurement kind
/// (grams, count, cup, spoon), so the 95% range comes from the same
/// [KcalEstimator] as a photo that Kevin has measured. An item with no
/// amount gets one guessed serving and the wide, unmeasured range.
class FoodTextParser {
  const FoodTextParser._();

  /// Baseline spread of a guessed mass, the photo card's own default.
  static const _guessSigma = 0.35;

  /// Spread when even the serving is a guess ("with butter", "some rice").
  static const _vagueSigma = 0.5;

  // Longer, more specific keys first.
  static const _foods = <String, _Food>{
    'peanut butter': _Food(5.9, spoonG: 16, cupG: 258),
    'olive oil': _Food(8.8, spoonG: 13.5, sideG: 10),
    'butter': _Food(7.2, pieceG: 7, spoonG: 14, sideG: 7),
    'sweet potato': _Food(0.9, pieceG: 130, cupG: 200),
    'chicken breast': _Food(1.65, pieceG: 170, cupG: 140),
    'brown rice': _Food(1.1, cupG: 195),
    'green bean': _Food(0.35, cupG: 110),
    'french fries': _Food(3.1, cupG: 120),
    'egg white': _Food(0.52, pieceG: 33),
    'whole milk': _Food(0.61, cupG: 244, sideG: 30),
    'almond': _Food(5.8, pieceG: 1.2, cupG: 143),
    'walnut': _Food(6.5, pieceG: 4, cupG: 117),
    'cashew': _Food(5.5, pieceG: 1.5, cupG: 137),
    'nuts': _Food(6.0, cupG: 140),
    'egg': _Food(1.45, pieceG: 50),
    'toast': _Food(2.8, pieceG: 30),
    'bread': _Food(2.65, pieceG: 30),
    'bagel': _Food(2.6, pieceG: 100),
    'avocado': _Food(1.6, pieceG: 150, cupG: 150),
    'banana': _Food(0.89, pieceG: 118, cupG: 150),
    'apple': _Food(0.52, pieceG: 180, cupG: 125),
    'orange': _Food(0.47, pieceG: 130, cupG: 180),
    'rice': _Food(1.3, cupG: 160),
    'oatmeal': _Food(0.7, cupG: 240),
    'oats': _Food(3.8, cupG: 80),
    'yogurt': _Food(0.6, cupG: 245, sideG: 60),
    'milk': _Food(0.55, cupG: 244, sideG: 30),
    'coffee': _Food(0.02, cupG: 240),
    'honey': _Food(3.0, spoonG: 21, sideG: 10),
    'jam': _Food(2.5, spoonG: 20, sideG: 15),
    'cheese': _Food(3.5, pieceG: 20, cupG: 113, sideG: 20),
    'bacon': _Food(4.2, pieceG: 8),
    'sausage': _Food(3.0, pieceG: 50),
    'salmon': _Food(2.1, pieceG: 150, cupG: 140),
    'chicken': _Food(1.9, pieceG: 120, cupG: 140),
    'turkey': _Food(1.6, pieceG: 85, cupG: 140),
    'steak': _Food(2.5, pieceG: 200),
    'beef': _Food(2.5, cupG: 140),
    'tofu': _Food(1.2, pieceG: 85, cupG: 250),
    'pasta': _Food(1.6, cupG: 140),
    'lentil': _Food(1.2, cupG: 200),
    'bean': _Food(1.3, cupG: 170),
    'potato': _Food(0.9, pieceG: 170, cupG: 150),
    'broccoli': _Food(0.35, cupG: 90),
    'spinach': _Food(0.25, cupG: 30),
    'salad': _Food(0.2, cupG: 55),
    'tomato': _Food(0.2, pieceG: 120, cupG: 180),
    'carrot': _Food(0.4, pieceG: 60, cupG: 128),
    'pizza': _Food(2.7, pieceG: 110),
    'burger': _Food(2.5, pieceG: 200),
    'sandwich': _Food(2.3, pieceG: 200),
    'cereal': _Food(3.7, cupG: 40),
  };

  static const _words = <String, double>{
    'a': 1,
    'an': 1,
    'one': 1,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'nine': 9,
    'ten': 10,
    'eleven': 11,
    'twelve': 12,
    'couple': 2,
    'few': 3,
    'dozen': 12,
    'half': 0.5,
    'quarter': 0.25,
  };

  /// unit -> (kind, multiplier into that kind's own unit)
  static const _units = <String, (MeasurementKind, double)>{
    'g': (MeasurementKind.grams, 1),
    'gram': (MeasurementKind.grams, 1),
    'grams': (MeasurementKind.grams, 1),
    'kg': (MeasurementKind.grams, 1000),
    'oz': (MeasurementKind.grams, 28.35),
    'ounce': (MeasurementKind.grams, 28.35),
    'ounces': (MeasurementKind.grams, 28.35),
    'lb': (MeasurementKind.grams, 453.6),
    'lbs': (MeasurementKind.grams, 453.6),
    'cup': (MeasurementKind.cup, 1),
    'cups': (MeasurementKind.cup, 1),
    'glass': (MeasurementKind.cup, 1),
    'glasses': (MeasurementKind.cup, 1),
    'bowl': (MeasurementKind.cup, 1.5),
    'bowls': (MeasurementKind.cup, 1.5),
    'handful': (MeasurementKind.cup, 0.25),
    'handfuls': (MeasurementKind.cup, 0.25),
    'tbsp': (MeasurementKind.spoon, 1),
    'tablespoon': (MeasurementKind.spoon, 1),
    'tablespoons': (MeasurementKind.spoon, 1),
    'tsp': (MeasurementKind.spoon, 1 / 3),
    'teaspoon': (MeasurementKind.spoon, 1 / 3),
    'teaspoons': (MeasurementKind.spoon, 1 / 3),
    'slice': (MeasurementKind.count, 1),
    'slices': (MeasurementKind.count, 1),
    'piece': (MeasurementKind.count, 1),
    'pieces': (MeasurementKind.count, 1),
    'pc': (MeasurementKind.count, 1),
    'pcs': (MeasurementKind.count, 1),
  };

  static final _mealPrefix = RegExp(
    r'^\s*(?:please\s+)?(?:log\s+|add\s+)?(?:(?:for|my)\s+)?'
    r'(breakfast|lunch|dinner|snack)s?\b\s*(?:[:\-,]|i\s+(?:had|ate)|was)?\s*',
  );
  static final _filler = RegExp(
    r'^(?:i\s+(?:had|ate|have)|had|ate|some|about|around|roughly|maybe|'
    r'approximately|and|also|then|plus|the)\s+',
  );
  static final _splitter = RegExp(
    r'\s*(?:,|;|\n|\band\b|\bthen\b|\bplus\b|\balong with\b|&)\s*',
  );
  static final _qty = RegExp(
    r'^(\d+\s*/\s*\d+|\d+(?:[.,]\d+)?|[a-z]+)\s*([a-z]+)?\s*(?:of\s+)?(.*)$',
  );

  static ParsedMeal parse(String text) {
    var t = text.toLowerCase().trim();
    String? meal;
    final mp = _mealPrefix.firstMatch(t);
    if (mp != null) {
      meal = mp.group(1);
      t = t.substring(mp.end);
    }
    final foods = <ParsedFood>[];
    final unread = <String>[];
    for (final raw in t.split(_splitter)) {
      var seg = raw.trim().replaceAll(RegExp(r'[.!?]+$'), '');
      while (_filler.hasMatch(seg)) {
        seg = seg.replaceFirst(_filler, '');
      }
      if (seg.isEmpty) continue;
      // "toast with butter": the second food is a side with its own range.
      final parts = seg.split(RegExp(r'\s+with\s+'));
      for (var p = 0; p < parts.length; p++) {
        final part = parts[p].trim();
        if (part.isEmpty) continue;
        final f = _one(part, side: p > 0);
        if (f == null) {
          unread.add(part);
        } else {
          foods.add(f);
        }
      }
    }
    return ParsedMeal(meal: meal, foods: foods, unread: unread);
  }

  static double? _number(String s) {
    final frac = RegExp(r'^(\d+)\s*/\s*(\d+)$').firstMatch(s);
    if (frac != null) {
      final d = double.parse(frac.group(2)!);
      return d == 0 ? null : double.parse(frac.group(1)!) / d;
    }
    final n = double.tryParse(s.replaceAll(',', '.'));
    return n ?? _words[s];
  }

  static (String, _Food)? _lookup(String name) {
    for (final e in _foods.entries) {
      if (RegExp('\\b${e.key}s?\\b').hasMatch(name)) return (e.key, e.value);
    }
    final d = TypicalDensity.lookup(name);
    return d == null ? null : (name, _Food(d));
  }

  static ParsedFood? _one(String part, {required bool side}) {
    var kind = MeasurementKind.count;
    var quantity = 1.0;
    var hasQuantity = false;
    var multiplier = 1.0;
    var rest = part
        .replaceFirst(RegExp(r'^half an? dozen\b'), '6')
        .replaceFirst(RegExp(r'^an? couple of\b|^a couple\b'), '2')
        .replaceFirst(RegExp(r'^an? few\b'), '3');

    final m = _qty.firstMatch(rest);
    final n = m == null ? null : _number(m.group(1)!);
    if (m != null && n != null) {
      quantity = n;
      hasQuantity = true;
      final word = m.group(2);
      final unit = word == null ? null : _units[word];
      if (unit != null) {
        kind = unit.$1;
        multiplier = unit.$2;
        rest = m.group(3)!;
      } else {
        // "two eggs", "half an avocado": a count, and the word after the
        // number is part of the food name.
        rest = '${word ?? ''} ${m.group(3)!}'.trim();
      }
    }
    rest = rest
        .replaceFirst(RegExp(r'^(?:of\s+)?(?:an?\s+|the\s+)?'), '')
        .trim();
    final found = _lookup(rest.isEmpty ? part : rest);
    if (found == null) return null;
    final (key, food) = found;
    final name = _title(key);

    FoodItemEstimate build(double mass, double sigma) => FoodItemEstimate(
      name: name,
      massG: mass,
      kcalPerG: food.kcalPerG,
      massSigma: sigma,
      gramsPerCount: food.pieceG,
      gramsPerCup: food.cupG,
      gramsPerSpoon: food.spoonG,
    );

    // A stated amount becomes a measurement, so the range narrows exactly
    // as it does when Kevin weighs a photographed item. A count of a food
    // with no known piece weight cannot be turned into grams: it falls
    // through to a guessed serving instead.
    final usable =
        hasQuantity && (kind != MeasurementKind.count || food.pieceG != null);
    final value = quantity * multiplier;
    if (usable && value.isFinite && value > 0) {
      final measurement = Measurement(kind, value);
      final mass = build(1, _guessSigma).massFor(measurement)!;
      return ParsedFood(
        source: part,
        item: build(mass, _guessSigma),
        measurement: measurement,
      );
    }
    final serving = side
        ? (food.sideG ?? _serving(food) * 0.5)
        : _serving(food);
    return ParsedFood(
      source: part,
      item: build(serving, side || !hasQuantity ? _vagueSigma : _guessSigma),
      measurement: null,
    );
  }

  static double _serving(_Food f) =>
      f.pieceG != null && f.pieceG! >= 20 ? f.pieceG! : f.cupG * 0.75;

  static String _title(String key) =>
      key.isEmpty ? key : key[0].toUpperCase() + key.substring(1);
}
