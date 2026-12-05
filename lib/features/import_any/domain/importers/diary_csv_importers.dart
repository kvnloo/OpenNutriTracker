import 'package:opennutritracker/features/import_any/domain/csv_table.dart';
import 'package:opennutritracker/features/import_any/domain/imported_entry.dart';
import 'package:opennutritracker/features/import_any/domain/importers/import_result.dart';
import 'package:opennutritracker/features/import_any/domain/importers/nutrient_columns.dart';

/// MyFitnessPal's "Nutrition Summary" CSV (Reports > Export Data): one row per
/// diary line with `Date`, `Meal`, `Calories`, and per-nutrient columns such as
/// `Fat (g)`, `Carbohydrates (g)`, `Protein (g)`, `Sodium (mg)`. A `Food Name`
/// style column is used when the export has one; older exports carry only the
/// meal, and the entry is then named after it.
class MyFitnessPalImporter {
  static bool matches(CsvTable t) =>
      t.hasAny(['Date']) &&
      t.hasAny(['Meal']) &&
      t.hasAny(['Calories']) &&
      (t.hasAny(['Carbohydrates (g)']) || t.hasAny(['Fat (g)'])) &&
      !t.hasAny(['meal_type', 'mealtype']);

  static ImportResult parse(CsvTable t) {
    final cols = NutrientColumns.from(t);
    final dateI = t.indexOf(['Date']);
    final mealI = t.indexOf(['Meal']);
    final nameI = t.indexOf(['Food Name', 'Food', 'Name', 'Description']);
    final out = <ImportedEntry>[];
    var skipped = 0;
    for (final row in t.rows) {
      final date = CellParse.date(t.cell(row, dateI));
      final slot = MealSlots.parse(t.cell(row, mealI));
      final name = t.cell(row, nameI);
      final e = date == null
          ? null
          : cols.entry(
              t,
              row,
              dateTime: stampFor(date, null, slot),
              name: name.isNotEmpty
                  ? name
                  : '${_title(t.cell(row, mealI))} (MyFitnessPal)',
              slot: slot,
              source: ImportSource.myFitnessPal,
            );
      e == null ? skipped++ : out.add(e);
    }
    return ImportResult(
      source: ImportSource.myFitnessPal,
      entries: out,
      warnings: [
        if (skipped > 0) '$skipped rows had no readable date or calories.',
      ],
    );
  }

  static String _title(String s) =>
      s.isEmpty ? 'Meal' : s[0].toUpperCase() + s.substring(1);
}

/// Lifesum's data export: a zip of CSV and JSON files from
/// account.lifesum.com/your-data. Lifesum does not publish the column names, so
/// this reads the food diary by header aliases (`date`, `meal_type`, `title` /
/// `food`, `calories`, `carbs`, `fat`, `protein`, ...). A diary file whose
/// headers it cannot place goes to the column-mapping screen, never to a
/// silent miss.
class LifesumImporter {
  static bool matches(CsvTable t, String fileName) {
    final fromLifesum = fileName.toLowerCase().contains('lifesum');
    final hasMealType = t.hasAny(['meal_type', 'mealtype', 'meal type']);
    final hasFood = t.hasAny(['title', 'food', 'food_name', 'item', 'name']);
    return t.hasAny(['date', 'day', 'date_time']) &&
        t.hasAny(['calories', 'kcal', 'energy']) &&
        hasFood &&
        (hasMealType || fromLifesum);
  }

  static ImportResult parse(CsvTable t) {
    final cols = NutrientColumns.from(t);
    final dateI = t.indexOf(['date', 'day', 'date_time']);
    final timeI = t.indexOf(['time']);
    final mealI = t.indexOf(['meal_type', 'mealtype', 'meal type', 'meal']);
    final nameI = t.indexOf(['title', 'food', 'food_name', 'item', 'name']);
    final brandI = t.indexOf(['brand', 'brands']);
    final amountI = t.indexOf(['amount', 'serving', 'portion']);
    final out = <ImportedEntry>[];
    var skipped = 0;
    for (final row in t.rows) {
      final date = CellParse.date(t.cell(row, dateI));
      final slot = MealSlots.parse(t.cell(row, mealI));
      final brand = t.cell(row, brandI);
      final amount = t.cell(row, amountI);
      var name = t.cell(row, nameI);
      if (brand.isNotEmpty) name = '$name ($brand)';
      if (amount.isNotEmpty && !RegExp(r'^\d+(\.\d+)?$').hasMatch(amount)) {
        name = '$name, $amount';
      }
      final e = date == null || name.isEmpty
          ? null
          : cols.entry(
              t,
              row,
              dateTime: stampFor(date, t.cell(row, timeI), slot),
              name: name,
              slot: slot,
              source: ImportSource.lifesum,
            );
      e == null ? skipped++ : out.add(e);
    }
    return ImportResult(
      source: ImportSource.lifesum,
      entries: out,
      warnings: [
        if (skipped > 0)
          '$skipped rows had no readable date, name or calories.',
      ],
    );
  }
}

/// Cronometer's two nutrition exports (Settings > Account > Export Data):
///
/// * **Food & Recipe Entries** (`servings.csv`): `Day, Time, Group, Food Name,
///   Amount, Energy (kcal), ... Carbs (g), Fat (g), Protein (g)`, one row per
///   logged food. Free accounts get only `Day, Time, Group, Food Name, Amount,
///   Category` with no nutrients; that file is read as names and then refused
///   with a warning, because a zero-calorie diary would be wrong.
/// * **Daily Nutrition** (`dailysummary.csv`): `Date, Energy (kcal), Carbs (g),
///   ...`, one row per day, imported as one "Daily total" entry per day.
class CronometerImporter {
  static bool matchesServings(CsvTable t) =>
      t.hasAny(['Day']) &&
      t.hasAny(['Group']) &&
      t.hasAny(['Food Name']) &&
      t.hasAny(['Amount']);

  static bool matchesDaily(CsvTable t) =>
      t.hasAny(['Date']) &&
      t.hasAny(['Energy (kcal)']) &&
      t.hasAny(['Carbs (g)']) &&
      !t.hasAny(['Food Name']);

  static ImportResult parseServings(CsvTable t) {
    final cols = NutrientColumns.from(t);
    if (cols.kcal < 0) {
      return const ImportResult(
        source: ImportSource.cronometer,
        warnings: [
          'This Cronometer file has food names but no nutrient columns '
              '(free accounts export it that way). Export "Daily Nutrition" '
              'as well, or map the columns yourself.',
        ],
      );
    }
    final dayI = t.indexOf(['Day']);
    final timeI = t.indexOf(['Time']);
    final groupI = t.indexOf(['Group']);
    final nameI = t.indexOf(['Food Name']);
    final amountI = t.indexOf(['Amount']);
    final out = <ImportedEntry>[];
    var skipped = 0;
    for (final row in t.rows) {
      final date = CellParse.date(t.cell(row, dayI));
      final slot = MealSlots.parse(t.cell(row, groupI));
      final amount = t.cell(row, amountI);
      final base = t.cell(row, nameI);
      final name = amount.isEmpty ? base : '$base ($amount)';
      final e = date == null || base.isEmpty
          ? null
          : cols.entry(
              t,
              row,
              dateTime: stampFor(date, t.cell(row, timeI), slot),
              name: name,
              slot: slot,
              source: ImportSource.cronometer,
            );
      e == null ? skipped++ : out.add(e);
    }
    return ImportResult(
      source: ImportSource.cronometer,
      entries: out,
      warnings: [
        if (skipped > 0)
          '$skipped rows had no readable date, name or calories.',
      ],
    );
  }

  static ImportResult parseDaily(CsvTable t) {
    final cols = NutrientColumns.from(t);
    final dateI = t.indexOf(['Date']);
    final out = <ImportedEntry>[];
    var skipped = 0;
    for (final row in t.rows) {
      final date = CellParse.date(t.cell(row, dateI));
      final e = date == null
          ? null
          : cols.entry(
              t,
              row,
              dateTime: stampFor(date, null, 'lunch'),
              name: 'Daily total (Cronometer)',
              slot: 'lunch',
              source: ImportSource.cronometer,
            );
      e == null ? skipped++ : out.add(e);
    }
    return ImportResult(
      source: ImportSource.cronometer,
      entries: out,
      warnings: [
        'Daily Nutrition has one row per day, so each day imports as a single '
            '"Daily total" entry, not separate foods.',
        if (skipped > 0) '$skipped rows had no readable date or calories.',
      ],
    );
  }
}
