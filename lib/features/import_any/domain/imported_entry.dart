import 'package:equatable/equatable.dart';

/// Which kind of file an import came from. [label] is what the preview shows.
enum ImportSource {
  ownFormat('OpenNutriTracker export'),
  myFitnessPal('MyFitnessPal'),
  lifesum('Lifesum'),
  cronometer('Cronometer'),
  appleHealth('Apple Health'),
  healthConnect('Google Health Connect'),
  mapped('Custom column mapping');

  const ImportSource(this.label);
  final String label;
}

/// One logged food, normalised from any source. Totals are for the whole
/// entry (not per 100 g), in kcal / grams / milligrams. A null nutrient is
/// unknown, never zero.
class ImportedEntry extends Equatable {
  final DateTime dateTime;
  final String name;

  /// 'breakfast' | 'lunch' | 'dinner' | 'snack'
  final String mealSlot;
  final double kcal;
  final double? carbsG;
  final double? fatG;
  final double? proteinG;
  final double? fiberG;
  final double? sugarsG;
  final double? satFatG;
  final double? sodiumMg;
  final double? cholesterolMg;
  final double? potassiumMg;
  final ImportSource source;

  const ImportedEntry({
    required this.dateTime,
    required this.name,
    required this.mealSlot,
    required this.kcal,
    required this.source,
    this.carbsG,
    this.fatG,
    this.proteinG,
    this.fiberG,
    this.sugarsG,
    this.satFatG,
    this.sodiumMg,
    this.cholesterolMg,
    this.potassiumMg,
  });

  @override
  List<Object?> get props => [
    dateTime,
    name,
    mealSlot,
    kcal,
    carbsG,
    fatG,
    proteinG,
    fiberG,
    sugarsG,
    satFatG,
    sodiumMg,
    cholesterolMg,
    potassiumMg,
    source,
  ];
}

/// Meal-slot helpers shared by the importers.
class MealSlots {
  static const slots = ['breakfast', 'lunch', 'dinner', 'snack'];

  /// Maps free text ("Breakfast", "Snacks", "Dinner/Supper", "Uncategorized")
  /// to a slot. Unknown text is a snack, the app's catch-all.
  static String parse(String? raw) {
    final t = (raw ?? '').toLowerCase();
    if (t.contains('break') || t.contains('morning')) return 'breakfast';
    if (t.contains('lunch') || t.contains('noon')) return 'lunch';
    if (t.contains('dinner') || t.contains('supper') || t.contains('evening')) {
      return 'dinner';
    }
    return 'snack';
  }

  /// A wall-clock time to give an entry that only carries a date.
  static (int, int) defaultTime(String slot) => switch (slot) {
    'breakfast' => (8, 0),
    'lunch' => (12, 30),
    'dinner' => (18, 30),
    _ => (15, 30),
  };

  /// The slot a clock time most plausibly belongs to.
  static String fromHour(int hour) {
    if (hour < 10) return 'breakfast';
    if (hour < 14) return 'lunch';
    if (hour < 17) return 'snack';
    if (hour < 21) return 'dinner';
    return 'snack';
  }
}
