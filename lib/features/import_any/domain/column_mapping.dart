import 'package:opennutritracker/features/import_any/domain/csv_table.dart';
import 'package:opennutritracker/features/import_any/domain/imported_entry.dart';
import 'package:opennutritracker/features/import_any/domain/importers/import_result.dart';
import 'package:opennutritracker/features/import_any/domain/importers/nutrient_columns.dart';

/// Which CSV column holds what, as chosen on the mapping screen. -1 = none.
/// Date and calories are required; the rest improve the entry.
class ColumnMapping {
  final int date, time, meal, name, kcal, carbs, fat, protein;
  const ColumnMapping({
    this.date = -1,
    this.time = -1,
    this.meal = -1,
    this.name = -1,
    this.kcal = -1,
    this.carbs = -1,
    this.fat = -1,
    this.protein = -1,
  });

  bool get isUsable => date >= 0 && kcal >= 0;

  ColumnMapping copyWith({
    int? date,
    int? time,
    int? meal,
    int? name,
    int? kcal,
    int? carbs,
    int? fat,
    int? protein,
  }) => ColumnMapping(
    date: date ?? this.date,
    time: time ?? this.time,
    meal: meal ?? this.meal,
    name: name ?? this.name,
    kcal: kcal ?? this.kcal,
    carbs: carbs ?? this.carbs,
    fat: fat ?? this.fat,
    protein: protein ?? this.protein,
  );

  /// A first guess from the header names, for the screen to start from.
  static ColumnMapping guess(CsvTable t) {
    final n = NutrientColumns.from(t);
    return ColumnMapping(
      date: t.indexOf(['date', 'day', 'logged', 'timestamp', 'datetime']),
      time: t.indexOf(['time']),
      meal: t.indexOf(['meal', 'meal_type', 'group', 'category', 'type']),
      name: t.indexOf(['food', 'food name', 'name', 'title', 'item']),
      kcal: n.kcal,
      carbs: n.carbs,
      fat: n.fat,
      protein: n.protein,
    );
  }

  static ImportResult apply(CsvTable t, ColumnMapping m) {
    final out = <ImportedEntry>[];
    var skipped = 0;
    for (final row in t.rows) {
      final date = CellParse.date(t.cell(row, m.date));
      final kcal = CellParse.number(t.cell(row, m.kcal));
      if (date == null || kcal == null) {
        skipped++;
        continue;
      }
      final mealText = t.cell(row, m.meal);
      final timeText = m.time >= 0 ? t.cell(row, m.time) : null;
      final slot = mealText.isNotEmpty
          ? MealSlots.parse(mealText)
          : (CellParse.time(timeText) != null
                ? MealSlots.fromHour(CellParse.time(timeText)!.$1)
                : (date.hour != 0 ? MealSlots.fromHour(date.hour) : 'snack'));
      final name = t.cell(row, m.name);
      out.add(
        ImportedEntry(
          dateTime: stampFor(date, timeText, slot),
          name: name.isEmpty ? 'Imported food' : name,
          mealSlot: slot,
          kcal: kcal,
          carbsG: CellParse.number(t.cell(row, m.carbs)),
          fatG: CellParse.number(t.cell(row, m.fat)),
          proteinG: CellParse.number(t.cell(row, m.protein)),
          source: ImportSource.mapped,
        ),
      );
    }
    return ImportResult(
      source: ImportSource.mapped,
      entries: out,
      warnings: [
        if (skipped > 0) '$skipped rows had no readable date or calories.',
      ],
    );
  }
}
