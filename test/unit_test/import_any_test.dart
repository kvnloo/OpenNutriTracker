import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/features/import_any/domain/archive_reader.dart';
import 'package:opennutritracker/features/import_any/domain/column_mapping.dart';
import 'package:opennutritracker/features/import_any/domain/csv_table.dart';
import 'package:opennutritracker/features/import_any/domain/entry_converter.dart';
import 'package:opennutritracker/features/import_any/domain/import_detector.dart';
import 'package:opennutritracker/features/import_any/domain/imported_entry.dart';

const _dir = 'test/fixtures/import_any';
Uint8List _fx(String n) => File('$_dir/$n').readAsBytesSync();

DetectionOutcome _detect(String n) => ImportDetector.detect(n, _fx(n));

void main() {
  group('MyFitnessPal', () {
    test('is detected and read; a bad row is counted, not silently lost', () {
      final o = _detect('mfp_nutrition_summary.csv');
      expect(o.results, hasLength(1));
      final r = o.results.single;
      expect(r.source, ImportSource.myFitnessPal);
      expect(r.entries, hasLength(3));
      expect(r.warnings.single, contains('1 rows'));
      final lunch = r.entries[1];
      expect(lunch.kcal, 1050);
      expect(lunch.mealSlot, 'lunch');
      expect(lunch.dateTime.day, 1);
      expect(lunch.sodiumMg, 1800);
      expect(r.entries[2].mealSlot, 'snack');
    });
  });

  group('Lifesum', () {
    test('reads a semicolon file with decimal commas', () {
      final r = _detect('lifesum_diary.csv').results.single;
      expect(r.source, ImportSource.lifesum);
      expect(r.entries, hasLength(2));
      expect(r.entries[0].kcal, 310.5);
      expect(r.entries[0].name, 'Oatmeal (Synthetic Mills), 1 bowl');
      expect(r.entries[0].mealSlot, 'breakfast');
      expect(r.entries[1].dateTime.month, 3); // 01.03.2026 is 1 March
      expect(r.entries[1].fatG, 4);
    });
  });

  group('Cronometer', () {
    test('servings: names, times and quoted commas', () {
      final r = _detect('cronometer_servings.csv').results.single;
      expect(r.source, ImportSource.cronometer);
      expect(r.entries, hasLength(2));
      expect(r.entries[0].name, 'Greek Yogurt, plain (170 g)');
      expect(r.entries[0].dateTime.hour, 8);
      expect(r.entries[1].dateTime.hour, 19);
      expect(r.entries[1].proteinG, 34);
    });

    test('daily summary becomes one entry a day, and says so', () {
      final r = _detect('cronometer_dailysummary.csv').results.single;
      expect(r.entries.map((e) => e.kcal), [1900, 2100]);
      expect(r.warnings.first, contains('one row per day'));
    });

    test('a free-account servings file with no nutrients is refused', () {
      const csv =
          'Day,Time,Group,Food Name,Amount,Category\n'
          '2026-03-01,08:00,Breakfast,Egg,1,Eggs\n';
      final o = ImportDetector.detect(
        'servings.csv',
        Uint8List.fromList(utf8.encode(csv)),
      );
      expect(o.results.single.count, 0);
      expect(o.results.single.warnings.single, contains('no nutrient'));
    });
  });

  group('Apple Health', () {
    test('reads food correlations and loose records, ignores steps', () {
      final r = _detect('apple_health_export.xml').results.single;
      expect(r.source, ImportSource.appleHealth);
      expect(r.entries, hasLength(2));
      final toast = r.entries.firstWhere((e) => e.name == 'Toast & jam');
      expect(toast.kcal, 180);
      expect(toast.proteinG, 5);
      expect(toast.sodiumMg, 250);
      expect(toast.fatG, isNull); // unknown stays unknown
      final loose = r.entries.firstWhere((e) => e.kcal == 600);
      expect(loose.carbsG, 70);
      expect(loose.mealSlot, 'dinner');
    });
  });

  group('Health Connect', () {
    test('reads nutrition points; a missing name gets a label', () {
      final r = _detect('health_connect_nutrition.json').results.single;
      expect(r.source, ImportSource.healthConnect);
      expect(r.entries, hasLength(2));
      expect(r.entries[0].name, 'Chicken salad');
      expect(r.entries[0].mealSlot, 'lunch');
      expect(r.entries[1].name, 'Food (Health Connect)');
      expect(r.entries[1].mealSlot, 'breakfast');
    });
  });

  group('unknown CSV', () {
    test('goes to column mapping instead of failing', () {
      final o = _detect('unknown_log.csv');
      expect(o.results, isEmpty);
      final u = o.needsMapping.single;
      final guess = ColumnMapping.guess(u.table);
      expect(guess.kcal, u.table.headers.indexOf('kcal'));
      final mapped = ColumnMapping.apply(
        u.table,
        guess.copyWith(
          date: u.table.headers.indexOf('when'),
          name: u.table.headers.indexOf('what'),
        ),
      );
      expect(mapped.entries, hasLength(2));
      expect(mapped.entries[0].dateTime.hour, 12);
      expect(mapped.entries[0].mealSlot, 'lunch');
      expect(mapped.entries[1].name, 'Pasta');
    });
  });

  group('archives', () {
    test('zip and tar.gz holding a CSV are opened and detected', () {
      final arc = Archive()
        ..addFile(
          ArchiveFile.bytes(
            'nested/servings.csv',
            _fx('cronometer_servings.csv'),
          ),
        )
        ..addFile(ArchiveFile.bytes('photo.jpg', Uint8List.fromList([1, 2, 3])))
        ..addFile(ArchiveFile.bytes('__MACOSX/._servings.csv', Uint8List(4)));
      final zip = Uint8List.fromList(ZipEncoder().encode(arc));
      final tgz = Uint8List.fromList(
        GZipEncoder().encode(TarEncoder().encode(arc)),
      );
      for (final (name, bytes) in [('x.zip', zip), ('x.tar.gz', tgz)]) {
        final o = ImportDetector.detect(name, bytes);
        expect(o.results.single.source, ImportSource.cronometer, reason: name);
        expect(o.ignored, contains('photo.jpg'), reason: name);
      }
    });

    test('an empty file is refused with words', () {
      expect(
        () => ArchiveReader.read('a.csv', Uint8List(0)),
        throwsA(isA<ArchiveReadException>()),
      );
    });
  });

  group('our own export', () {
    test('imports back to the same diary (round trip)', () {
      final entries = _detect('cronometer_servings.csv').results.single.entries;
      final original = entries.map(EntryConverter.toIntake).toList();
      final json = jsonEncode([
        for (final i in original) IntakeDBO.fromIntakeEntity(i).toJson(),
      ]);
      final zip = Uint8List.fromList(
        ZipEncoder().encode(
          Archive()..addFile(
            ArchiveFile.bytes(
              'user_intake.json',
              Uint8List.fromList(utf8.encode(json)),
            ),
          ),
        ),
      );
      final r = ImportDetector.detect(
        'opennutritracker-export.zip',
        zip,
      ).results.single;
      expect(r.source, ImportSource.ownFormat);
      final back = r.nativeIntakes.map(IntakeEntity.fromIntakeDBO).toList();
      expect(back.map((i) => i.id), original.map((i) => i.id));
      expect(back.map((i) => i.totalKcal), original.map((i) => i.totalKcal));
      expect(back.map((i) => i.dateTime), original.map((i) => i.dateTime));
    });
  });

  group('converter', () {
    test('a diary entry adds up to what the source said', () {
      final e = _detect('mfp_nutrition_summary.csv').results.single.entries[1];
      final i = EntryConverter.toIntake(e);
      expect(i.totalKcal, closeTo(1050, 0.001));
      expect(i.totalCarbsGram, closeTo(120, 0.001));
      expect(i.type.name, 'lunch');
    });

    test('the same entry always gets the same id', () {
      final e = _detect('lifesum_diary.csv').results.single.entries[0];
      expect(EntryConverter.toIntake(e).id, EntryConverter.toIntake(e).id);
    });
  });

  group('cell parsing', () {
    test('numbers', () {
      expect(CellParse.number('1,234.5'), 1234.5);
      expect(CellParse.number('1.234,5'), 1234.5);
      expect(CellParse.number('12,5'), 12.5);
      expect(CellParse.number('1,050'), 1050);
      expect(CellParse.number(''), isNull);
      expect(CellParse.number('-'), isNull);
    });
    test('times', () {
      expect(CellParse.time('8:33 AM'), (8, 33));
      expect(CellParse.time('12:05 AM'), (0, 5));
      expect(CellParse.time('7:30 PM'), (19, 30));
    });
  });
}
