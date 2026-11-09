import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/import_any/domain/column_mapping.dart';
import 'package:opennutritracker/features/import_any/domain/import_detector.dart';
import 'package:opennutritracker/features/import_any/domain/importers/import_result.dart';
import 'package:opennutritracker/features/import_any/domain/write_imported_usecase.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Pick a file from any app, see what it was detected as and what it holds,
/// then import. Everything runs on the phone.
class ImportAnyScreen extends StatefulWidget {
  const ImportAnyScreen({super.key});

  @override
  State<ImportAnyScreen> createState() => _ImportAnyScreenState();
}

class _ImportAnyScreenState extends State<ImportAnyScreen> {
  DetectionOutcome? _outcome;
  List<ImportResult> _ready = const [];
  UnrecognisedCsv? _mapping;
  ColumnMapping _map = const ColumnMapping();
  String? _error;
  String? _done;
  bool _busy = false;

  Future<void> _pick() async {
    setState(() {
      _error = null;
      _done = null;
    });
    final picked = await FilePicker.pickFile(type: FileType.any);
    if (picked == null || picked.path == null) return;
    try {
      final Uint8List bytes = await File(picked.path!).readAsBytes();
      final outcome = ImportDetector.detect(picked.name, bytes);
      setState(() {
        _outcome = outcome;
        _ready = outcome.results;
        _mapping = outcome.needsMapping.isEmpty
            ? null
            : outcome.needsMapping.first;
        if (_mapping != null) _map = ColumnMapping.guess(_mapping!.table);
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _outcome = null;
        _error = S.of(context).importAnyUnreadable('$e');
      });
    }
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    final results = [..._ready];
    final m = _mapping;
    if (m != null && _map.isUsable) {
      results.add(ColumnMapping.apply(m.table, _map));
    }
    final out = await locator<WriteImportedUsecase>().write(results);
    locator<HomeBloc>().add(const LoadItemsEvent());
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(RefreshCalendarDayEvent());
    if (!mounted) return;
    setState(() {
      _busy = false;
      _outcome = null;
      _mapping = null;
      _ready = const [];
      _done = S.of(context).importAnyDone(out.written, out.alreadyThere);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final outcome = _outcome;
    final count = _ready.fold<int>(0, (n, r) => n + r.count);
    final mappedCount = _mapping != null && _map.isUsable
        ? ColumnMapping.apply(_mapping!.table, _map).count
        : 0;
    final total = count + mappedCount;
    return Scaffold(
      appBar: AppBar(title: Text(s.importAnyTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.importAnyHint),
          const SizedBox(height: 12),
          Semantics(
            identifier: 'import-any-choose-file',
            child: FilledButton.icon(
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.upload_file_rounded),
              label: Text(s.importAnyChooseFile),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (_done != null) ...[
            const SizedBox(height: 12),
            Text(_done!, style: Theme.of(context).textTheme.titleMedium),
          ],
          if (outcome != null) ...[
            const SizedBox(height: 16),
            for (final r in _ready) ...[
              Text(
                s.importAnyDetected(r.source.label),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(s.importAnyCount(r.count)),
              for (final w in r.warnings) Text(w),
              const SizedBox(height: 8),
            ],
            if (_mapping != null) _mappingEditor(context, s),
            if (outcome.ignored.isNotEmpty)
              Text(
                s.importAnyIgnored(outcome.ignored.take(8).join(', ')),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            const SizedBox(height: 12),
            Semantics(
              identifier: 'import-any-confirm',
              child: FilledButton(
                onPressed: _busy || total == 0 ? null : _import,
                child: Text(
                  '${s.importAnyConfirm} · ${s.importAnyCount(total)}',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _mappingEditor(BuildContext context, S s) {
    final t = _mapping!.table;
    Widget pick(
      String id,
      String label,
      int value,
      ColumnMapping Function(int) set,
    ) {
      return Semantics(
        identifier: id,
        child: DropdownButtonFormField<int>(
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            DropdownMenuItem(value: -1, child: Text(s.importAnyColumnNone)),
            for (var i = 0; i < t.headers.length; i++)
              DropdownMenuItem(
                value: i,
                child: Text(
                  t.headers[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(() => _map = set(v ?? -1)),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.importAnyNeedsMapping),
        pick(
          'import-any-map-date',
          s.importAnyColumnDate,
          _map.date,
          (v) => _map.copyWith(date: v),
        ),
        pick(
          'import-any-map-time',
          s.importAnyColumnTime,
          _map.time,
          (v) => _map.copyWith(time: v),
        ),
        pick(
          'import-any-map-meal',
          s.importAnyColumnMeal,
          _map.meal,
          (v) => _map.copyWith(meal: v),
        ),
        pick(
          'import-any-map-name',
          s.importAnyColumnName,
          _map.name,
          (v) => _map.copyWith(name: v),
        ),
        pick(
          'import-any-map-calories',
          s.importAnyColumnCalories,
          _map.kcal,
          (v) => _map.copyWith(kcal: v),
        ),
        pick(
          'import-any-map-carbs',
          s.importAnyColumnCarbs,
          _map.carbs,
          (v) => _map.copyWith(carbs: v),
        ),
        pick(
          'import-any-map-fat',
          s.importAnyColumnFat,
          _map.fat,
          (v) => _map.copyWith(fat: v),
        ),
        pick(
          'import-any-map-protein',
          s.importAnyColumnProtein,
          _map.protein,
          (v) => _map.copyWith(protein: v),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
