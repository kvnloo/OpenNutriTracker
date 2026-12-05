import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/features/import_any/domain/imported_entry.dart';

/// What one importer read from one file.
class ImportResult {
  final ImportSource source;

  /// Foods from another app, normalised.
  final List<ImportedEntry> entries;

  /// Diary rows from our own export, which already are intakes.
  final List<IntakeDBO> nativeIntakes;

  /// Rows or files skipped, said in words for the preview.
  final List<String> warnings;

  const ImportResult({
    required this.source,
    this.entries = const [],
    this.nativeIntakes = const [],
    this.warnings = const [],
  });

  int get count => entries.length + nativeIntakes.length;
}
