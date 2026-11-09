import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/import_any/domain/imported_entry.dart';

/// Turns an [ImportedEntry] into a diary entry.
///
/// The app stores nutrition per 100 g and an amount in grams. An import only
/// knows the total of what was eaten, so it is stored as 100 g of a food whose
/// per-100 g values *are* those totals: the diary then adds up to exactly what
/// the source said, whatever the real portion was.
class EntryConverter {
  static IntakeEntity toIntake(ImportedEntry e) {
    final id = IdGenerator.getContentID(
      'import|${e.source.name}|${e.dateTime.toIso8601String()}|'
      '${e.name}|${e.kcal}|${e.carbsG}|${e.fatG}|${e.proteinG}',
    );
    // Milligram fields are stored as grams, like Open Food Facts values.
    double? g(double? mg) => mg == null ? null : mg / 1000;
    return IntakeEntity(
      id: id,
      unit: 'g',
      amount: 100,
      type: IntakeTypeEntity.values.firstWhere(
        (t) => t.name == e.mealSlot,
        orElse: () => IntakeTypeEntity.snack,
      ),
      dateTime: e.dateTime,
      meal: MealEntity(
        code: id,
        name: e.name,
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: 'g',
        servingSize: '100 g',
        source: MealSourceEntity.custom,
        nutriments: MealNutrimentsEntity(
          energyKcal100: e.kcal,
          carbohydrates100: e.carbsG,
          fat100: e.fatG,
          proteins100: e.proteinG,
          sugars100: e.sugarsG,
          saturatedFat100: e.satFatG,
          fiber100: e.fiberG,
          cholesterol100: g(e.cholesterolMg),
          sodium100: g(e.sodiumMg),
          potassium100: g(e.potassiumMg),
        ),
      ),
    );
  }
}
