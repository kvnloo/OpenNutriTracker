import 'dart:convert';

import 'package:opennutritracker/features/import_any/domain/csv_table.dart';
import 'package:opennutritracker/features/import_any/domain/imported_entry.dart';
import 'package:opennutritracker/features/import_any/domain/importers/import_result.dart';

/// Apple Health `export.xml` (Health app > profile > Export All Health Data).
///
/// Reads only dietary records. Foods logged through a food app arrive as
/// `HKCorrelationTypeIdentifierFood` correlations holding one record per
/// nutrient; those become one entry per correlation, named from its
/// `HKFoodType` metadata. Dietary records outside a correlation are grouped by
/// start time and source. Everything else in the file (steps, heart rate,
/// workouts) is ignored on purpose. Read with regular expressions rather than a
/// DOM so a file of several hundred MB does not need to be built into a tree.
class AppleHealthImporter {
  static bool matches(String head) =>
      head.contains('<HealthData') || head.contains('HKQuantityTypeIdentifier');

  static const _prefix = 'HKQuantityTypeIdentifierDietary';

  static ImportResult parse(String xml) {
    final entries = <ImportedEntry>[];
    // Records inside food correlations.
    final corr = RegExp(
      r'<Correlation\b([^>]*)>(.*?)</Correlation>',
      dotAll: true,
    );
    final consumed = <(int, int)>[];
    for (final m in corr.allMatches(xml)) {
      if (!m.group(1)!.contains('HKCorrelationTypeIdentifierFood')) continue;
      consumed.add((m.start, m.end));
      final attrs = _attrs(m.group(1)!);
      final inner = m.group(2)!;
      final nutrients = _records(inner);
      final name = RegExp(
        r'key="HKFoodType"\s+value="([^"]*)"',
      ).firstMatch(inner)?.group(1);
      final e = _build(
        nutrients,
        _date(attrs['startDate']),
        name == null || name.isEmpty ? 'Food (Apple Health)' : _unescape(name),
      );
      if (e != null) entries.add(e);
    }
    // Loose dietary records, grouped by start time + source.
    final rest = StringBuffer();
    var from = 0;
    for (final c in consumed) {
      rest.write(xml.substring(from, c.$1));
      from = c.$2;
    }
    rest.write(xml.substring(from));
    final groups = <String, List<_Rec>>{};
    for (final r in _records(rest.toString())) {
      groups.putIfAbsent('${r.start}|${r.source}', () => []).add(r);
    }
    for (final g in groups.values) {
      final e = _build(g, _date(g.first.start), 'Food (Apple Health)');
      if (e != null) entries.add(e);
    }
    return ImportResult(
      source: ImportSource.appleHealth,
      entries: entries,
      warnings: [
        if (entries.isEmpty) 'No dietary records were found in this export.',
      ],
    );
  }

  static List<_Rec> _records(String s) {
    final out = <_Rec>[];
    for (final m in RegExp(r'<Record\b([^>]*?)/?>').allMatches(s)) {
      final a = _attrs(m.group(1)!);
      final type = a['type'] ?? '';
      if (!type.startsWith(_prefix)) continue;
      final v = double.tryParse(a['value'] ?? '');
      if (v == null || !v.isFinite) continue;
      out.add(
        _Rec(
          type.substring(_prefix.length),
          v,
          a['unit'] ?? '',
          a['startDate'] ?? '',
          a['sourceName'] ?? '',
        ),
      );
    }
    return out;
  }

  static Map<String, String> _attrs(String s) => {
    for (final m in RegExp(r'(\w+)="([^"]*)"').allMatches(s))
      m.group(1)!: m.group(2)!,
  };

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'");

  /// `2024-03-01 08:15:00 -0500`: the wall clock the person logged it at.
  static DateTime? _date(String? s) => CellParse.date(s);

  static ImportedEntry? _build(List<_Rec> rs, DateTime? when, String name) {
    if (when == null) return null;
    double? pick(String t, {double mgPerUnit = 1, bool gram = false}) {
      for (final r in rs) {
        if (r.type == t) return gram ? _grams(r) : _mg(r);
      }
      return null;
    }

    double? kcal;
    for (final r in rs) {
      if (r.type == 'EnergyConsumed') {
        kcal = r.unit.toLowerCase() == 'kj' ? r.value / 4.184 : r.value;
        if (r.unit == 'cal') kcal = r.value / 1000;
      }
    }
    if (kcal == null) return null;
    final slot = MealSlots.fromHour(when.hour);
    return ImportedEntry(
      dateTime: when,
      name: name,
      mealSlot: slot,
      kcal: kcal,
      carbsG: pick('Carbohydrates', gram: true),
      fatG: pick('FatTotal', gram: true),
      proteinG: pick('Protein', gram: true),
      fiberG: pick('Fiber', gram: true),
      sugarsG: pick('Sugar', gram: true),
      satFatG: pick('FatSaturated', gram: true),
      sodiumMg: pick('Sodium'),
      cholesterolMg: pick('Cholesterol'),
      potassiumMg: pick('Potassium'),
      source: ImportSource.appleHealth,
    );
  }

  static double _grams(_Rec r) => switch (r.unit) {
    'mg' => r.value / 1000,
    'mcg' || 'µg' => r.value / 1e6,
    _ => r.value,
  };

  static double _mg(_Rec r) => switch (r.unit) {
    'g' => r.value * 1000,
    'mcg' || 'µg' => r.value / 1000,
    _ => r.value,
  };
}

class _Rec {
  final String type, unit, start, source;
  final double value;
  const _Rec(this.type, this.value, this.unit, this.start, this.source);
}

/// A JSON dump of Health Connect nutrition records, in the shape the `health`
/// Flutter plugin writes for `HealthDataType.NUTRITION` (this app's own Health
/// Connect integration uses that plugin): a list of points, each with
/// `date_from` and a `value` holding `name`, `meal_type`, `calories`,
/// `protein`, `fat`, `carbs`. Also accepts the same list under a top-level
/// key. Health Connect has no export button of its own, so this is the shape
/// other tools produce from it.
class HealthConnectImporter {
  static bool matches(Object? json) {
    final l = _list(json);
    if (l == null || l.isEmpty) return false;
    return l.whereType<Map>().any((m) {
      final v = m['value'];
      return v is Map &&
          (v.containsKey('calories') || v['nutrition'] is Map) &&
          (m.containsKey('date_from') || m.containsKey('dateFrom'));
    });
  }

  static List? _list(Object? j) {
    if (j is List) return j;
    if (j is Map) {
      for (final v in j.values) {
        if (v is List && v.isNotEmpty && v.first is Map) return v;
      }
    }
    return null;
  }

  static ImportResult parse(Object? json) {
    final out = <ImportedEntry>[];
    var skipped = 0;
    for (final m in _list(json)!.whereType<Map>()) {
      var v = m['value'];
      if (v is Map && v['nutrition'] is Map) v = v['nutrition'];
      final when = DateTime.tryParse('${m['date_from'] ?? m['dateFrom']}');
      if (v is! Map || when == null) {
        skipped++;
        continue;
      }
      double? d(String k) => CellParse.number('${v[k] ?? ''}');
      final kcal = d('calories');
      if (kcal == null) {
        skipped++;
        continue;
      }
      final local = when.toLocal();
      final slot = MealSlots.parse('${v['meal_type'] ?? v['mealType'] ?? ''}');
      final name = '${v['name'] ?? ''}'.trim();
      out.add(
        ImportedEntry(
          dateTime: local,
          name: name.isEmpty || name == 'null' ? 'Food (Health Connect)' : name,
          mealSlot: v['meal_type'] == null && v['mealType'] == null
              ? MealSlots.fromHour(local.hour)
              : slot,
          kcal: kcal,
          carbsG: d('carbs'),
          fatG: d('fat'),
          proteinG: d('protein'),
          fiberG: d('fiber'),
          sugarsG: d('sugar'),
          sodiumMg: d('sodium') == null ? null : d('sodium')! * 1000,
          source: ImportSource.healthConnect,
        ),
      );
    }
    return ImportResult(
      source: ImportSource.healthConnect,
      entries: out,
      warnings: [if (skipped > 0) '$skipped records had no date or calories.'],
    );
  }

  static Object? decode(String text) => jsonDecode(text);
}
