import 'dart:convert';
import 'dart:typed_data';

import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/features/import_any/domain/archive_reader.dart';
import 'package:opennutritracker/features/import_any/domain/csv_table.dart';
import 'package:opennutritracker/features/import_any/domain/imported_entry.dart';
import 'package:opennutritracker/features/import_any/domain/importers/diary_csv_importers.dart';
import 'package:opennutritracker/features/import_any/domain/importers/health_importers.dart';
import 'package:opennutritracker/features/import_any/domain/importers/import_result.dart';

/// A CSV no known app wrote. The UI shows [table] and lets the person say which
/// column is which; [fileName] is only a label.
class UnrecognisedCsv {
  final String fileName;
  final CsvTable table;
  const UnrecognisedCsv(this.fileName, this.table);
}

/// Everything found in one pick.
class DetectionOutcome {
  final List<ImportResult> results;
  final List<UnrecognisedCsv> needsMapping;

  /// Files seen and deliberately not read (photos, PDFs, activity data), by
  /// name, so nothing is skipped without being said.
  final List<String> ignored;

  const DetectionOutcome({
    this.results = const [],
    this.needsMapping = const [],
    this.ignored = const [],
  });

  int get total => results.fold(0, (n, r) => n + r.count);
  bool get isEmpty =>
      results.every((r) => r.count == 0) && needsMapping.isEmpty;
}

/// Looks at each file in a pick and hands it to the importer whose shape it
/// has. Detection is by content (headers, root tags, JSON keys); the file name
/// is only a tie-breaker, because exports get renamed.
class ImportDetector {
  static DetectionOutcome detect(String fileName, Uint8List bytes) {
    final files = ArchiveReader.read(fileName, bytes);
    final results = <ImportResult>[];
    final mapping = <UnrecognisedCsv>[];
    final ignored = <String>[];

    final ownJson = files.where((f) => f.baseName == 'user_intake.json');
    final ownCsv = files.where((f) => f.baseName == 'user_intake.csv');
    final haveOwn = ownJson.isNotEmpty || ownCsv.isNotEmpty;

    if (haveOwn) {
      results.add(_own(ownJson.isNotEmpty ? ownJson.first : ownCsv.first));
    }

    for (final f in files) {
      final n = f.lowerName;
      if (haveOwn) {
        if (!n.endsWith('user_intake.json') && !n.endsWith('user_intake.csv')) {
          ignored.add(f.name);
        }
        continue;
      }
      if (n.endsWith('.csv') || n.endsWith('.tsv') || n.endsWith('.txt')) {
        final r = _csv(f, mapping);
        if (r != null) results.add(r);
      } else if (n.endsWith('.xml')) {
        final text = f.text;
        if (AppleHealthImporter.matches(
          text.substring(0, text.length.clamp(0, 4000)),
        )) {
          results.add(AppleHealthImporter.parse(text));
        } else {
          ignored.add(f.name);
        }
      } else if (n.endsWith('.json')) {
        Object? json;
        try {
          json = jsonDecode(f.text);
        } on FormatException {
          ignored.add(f.name);
          continue;
        }
        if (HealthConnectImporter.matches(json)) {
          results.add(HealthConnectImporter.parse(json));
        } else {
          ignored.add(f.name);
        }
      } else {
        ignored.add(f.name);
      }
    }
    return DetectionOutcome(
      results: results,
      needsMapping: mapping,
      ignored: ignored,
    );
  }

  static ImportResult? _csv(ImportFile f, List<UnrecognisedCsv> mapping) {
    final t = CsvTable.tryParse(f.text);
    if (t == null || t.rows.isEmpty) return null;
    if (CronometerImporter.matchesServings(t)) {
      return CronometerImporter.parseServings(t);
    }
    if (CronometerImporter.matchesDaily(t)) {
      return CronometerImporter.parseDaily(t);
    }
    if (LifesumImporter.matches(t, f.name)) return LifesumImporter.parse(t);
    if (MyFitnessPalImporter.matches(t)) return MyFitnessPalImporter.parse(t);
    mapping.add(UnrecognisedCsv(f.baseName, t));
    return null;
  }

  static ImportResult _own(ImportFile f) {
    final warnings = <String>[];
    List<IntakeDBO> intakes;
    try {
      if (f.lowerName.endsWith('.json')) {
        intakes = [
          for (final m in jsonDecode(f.text) as List)
            IntakeDBO.fromJson(Map<String, dynamic>.from(m as Map)),
        ];
      } else {
        intakes = CsvDataExporter.parseIntakesFromCsv(f.text);
      }
    } on Object catch (e) {
      warnings.add('Could not read ${f.baseName}: $e');
      intakes = const [];
    }
    return ImportResult(
      source: ImportSource.ownFormat,
      nativeIntakes: intakes,
      warnings: [
        ...warnings,
        'Only the diary is imported here. Use Settings > Import data to '
            'restore recipes, weight and goals from the same file.',
      ],
    );
  }
}
