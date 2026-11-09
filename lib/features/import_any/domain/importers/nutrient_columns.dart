import 'package:opennutritracker/features/import_any/domain/csv_table.dart';
import 'package:opennutritracker/features/import_any/domain/imported_entry.dart';

/// Where the optional nutrient columns sit in a CSV, found by header name.
class NutrientColumns {
  final int kcal, carbs, fat, protein, fiber, sugars, satFat;
  final int sodium, cholesterol, potassium;

  /// Whether sodium / cholesterol / potassium headers say grams, not mg.
  final bool sodiumInGrams;

  const NutrientColumns({
    required this.kcal,
    required this.carbs,
    required this.fat,
    required this.protein,
    required this.fiber,
    required this.sugars,
    required this.satFat,
    required this.sodium,
    required this.cholesterol,
    required this.potassium,
    required this.sodiumInGrams,
  });

  factory NutrientColumns.from(CsvTable t) {
    final sodium = t.indexOf(['Sodium (mg)', 'Sodium']);
    return NutrientColumns(
      kcal: t.indexOf([
        'Energy (kcal)',
        'Calories',
        'Calories (kcal)',
        'Energy',
        'kcal',
        'Cals',
      ]),
      carbs: t.indexOf([
        'Carbohydrates (g)',
        'Carbs (g)',
        'Carbohydrates',
        'Carbs',
        'Carbohydrate',
      ]),
      fat: t.indexOf(['Fat (g)', 'Total Fat', 'Fat']),
      protein: t.indexOf(['Protein (g)', 'Protein', 'Proteins']),
      fiber: t.indexOf(['Fiber (g)', 'Fibre (g)', 'Fiber', 'Fibre']),
      sugars: t.indexOf(['Sugars (g)', 'Sugar (g)', 'Sugars', 'Sugar']),
      satFat: t.indexOf([
        'Saturated Fat (g)',
        'Saturated Fat',
        'Saturates',
        'Sat Fat',
      ]),
      sodium: sodium,
      cholesterol: t.indexOf(['Cholesterol (mg)', 'Cholesterol']),
      potassium: t.indexOf(['Potassium (mg)', 'Potassium']),
      sodiumInGrams:
          sodium >= 0 &&
          CsvTable.normalise(t.headers[sodium]).endsWith('g') &&
          !CsvTable.normalise(t.headers[sodium]).endsWith('mg'),
    );
  }

  /// Builds an entry from [row]. Null when the row has no calories at all.
  ImportedEntry? entry(
    CsvTable t,
    List<String> row, {
    required DateTime dateTime,
    required String name,
    required String slot,
    required ImportSource source,
  }) {
    final kcalV = CellParse.number(t.cell(row, kcal));
    if (kcalV == null) return null;
    double? n(int i) => CellParse.number(t.cell(row, i));
    final sodiumV = n(sodium);
    return ImportedEntry(
      dateTime: dateTime,
      name: name,
      mealSlot: slot,
      kcal: kcalV,
      carbsG: n(carbs),
      fatG: n(fat),
      proteinG: n(protein),
      fiberG: n(fiber),
      sugarsG: n(sugars),
      satFatG: n(satFat),
      sodiumMg: sodiumV == null
          ? null
          : (sodiumInGrams ? sodiumV * 1000 : sodiumV),
      cholesterolMg: n(cholesterol),
      potassiumMg: n(potassium),
      source: source,
    );
  }
}

/// The wall-clock time for a row that carries a date and maybe a time.
DateTime stampFor(DateTime date, String? timeCell, String slot) {
  final t = CellParse.time(timeCell);
  if (t != null) return DateTime(date.year, date.month, date.day, t.$1, t.$2);
  if (date.hour != 0 || date.minute != 0) return date;
  final d = MealSlots.defaultTime(slot);
  return DateTime(date.year, date.month, date.day, d.$1, d.$2);
}
