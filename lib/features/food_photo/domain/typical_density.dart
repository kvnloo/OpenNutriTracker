/// Typical cooked energy densities (kcal per gram), used only when the
/// vision model names a food but gives no number. Round textbook values,
/// matched by keyword; an unknown food returns null and is dropped, never
/// guessed.
class TypicalDensity {
  const TypicalDensity._();

  // Longer, more specific keys first: "sweet potato" before "potato".
  static const _kcalPerG = <String, double>{
    'sweet potato': 0.9,
    'potato': 0.9,
    'french fries': 3.1,
    'fries': 3.1,
    'brown rice': 1.1,
    'rice': 1.3,
    'pasta': 1.6,
    'noodle': 1.4,
    'bread': 2.6,
    'toast': 2.8,
    'chicken breast': 1.65,
    'chicken': 1.9,
    'turkey': 1.6,
    'beef': 2.5,
    'steak': 2.5,
    'pork': 2.4,
    'bacon': 4.2,
    'sausage': 3.0,
    'salmon': 2.1,
    'fish': 1.4,
    'shrimp': 1.0,
    'tofu': 1.2,
    'egg': 1.5,
    'cheese': 3.5,
    'broccoli': 0.35,
    'cauliflower': 0.25,
    'spinach': 0.25,
    'salad': 0.2,
    'lettuce': 0.15,
    'tomato': 0.2,
    'carrot': 0.4,
    'cucumber': 0.15,
    'green bean': 0.35,
    'bean': 1.3,
    'lentil': 1.2,
    'avocado': 1.6,
    'banana': 0.9,
    'apple': 0.5,
    'pizza': 2.7,
    'burger': 2.5,
    'sandwich': 2.3,
    'oatmeal': 0.7,
    'yogurt': 0.6,
  };

  static double? lookup(String foodName) {
    final n = foodName.toLowerCase();
    for (final e in _kcalPerG.entries) {
      if (n.contains(e.key)) return e.value;
    }
    return null;
  }
}
