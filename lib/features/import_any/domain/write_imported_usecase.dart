import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/import_any/domain/entry_converter.dart';
import 'package:opennutritracker/features/import_any/domain/importers/import_result.dart';

class WriteImportedOutcome {
  final int written;

  /// Entries whose id was already in the diary, so were left alone.
  final int alreadyThere;
  const WriteImportedOutcome(this.written, this.alreadyThere);
}

/// Writes the diary entries of [ImportResult]s, one at a time under the
/// tracked-day lock, and bumps each day's totals like logging the food by hand.
/// An id already in the diary is skipped, so importing the same file twice
/// changes nothing the second time.
class WriteImportedUsecase {
  final AddIntakeUsecase _addIntake;
  final IntakeRepository _intakeRepository;
  final AddTrackedDayUsecase _trackedDay;
  final GetKcalGoalUsecase _kcalGoal;
  final GetMacroGoalUsecase _macroGoal;

  WriteImportedUsecase(
    this._addIntake,
    this._intakeRepository,
    this._trackedDay,
    this._kcalGoal,
    this._macroGoal,
  );

  Future<WriteImportedOutcome> write(List<ImportResult> results) async {
    final intakes = <IntakeEntity>[
      for (final r in results) ...[
        for (final e in r.entries) EntryConverter.toIntake(e),
        for (final n in r.nativeIntakes) IntakeEntity.fromIntakeDBO(n),
      ],
    ];
    final have = {
      for (final i in await _intakeRepository.getAllIntakesDBO()) i.id,
    };
    var written = 0;
    var already = 0;
    for (final intake in intakes) {
      if (have.contains(intake.id)) {
        already++;
        continue;
      }
      final done = await withTrackedDayLockOnProfile(() async {
        await _addIntake.addIntake(intake);
        await _ensureDay(intake.dateTime);
        await _trackedDay.addDayCaloriesTracked(
          intake.dateTime,
          intake.totalKcal,
        );
        await _trackedDay.addDayMacrosTracked(
          intake.dateTime,
          carbsTracked: intake.totalCarbsGram,
          fatTracked: intake.totalFatsGram,
          proteinTracked: intake.totalProteinsGram,
        );
        return true;
      }, startedOn: ProfileStamp.now());
      if (done != true) break;
      have.add(intake.id);
      written++;
    }
    return WriteImportedOutcome(written, already);
  }

  Future<void> _ensureDay(DateTime day) async {
    if (await _trackedDay.hasTrackedDay(day)) return;
    final kcal = await _kcalGoal.getKcalGoal();
    await _trackedDay.addNewTrackedDayIfAbsent(
      day,
      kcal,
      await _macroGoal.getCarbsGoal(kcal),
      await _macroGoal.getFatsGoal(kcal),
      await _macroGoal.getProteinsGoal(kcal),
    );
  }
}
