import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_picker/data/meal_recipe_source.dart';
import 'package:opennutritracker/features/meal_picker/domain/meal_recipe.dart';
import 'package:opennutritracker/features/meal_picker/domain/meal_scorer.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Home card "What should I eat?": three sliders re-rank a top-5 list.
///
/// Picking a meal opens the app's existing Quick Add sheet with the title
/// filled in, so the meal is logged through the normal diary path. The corpus
/// carries no energy figures, so the sheet asks for them rather than guessing.
class MealPickerCard extends StatefulWidget {
  /// Recipes to rank. When null the bundled corpus is loaded.
  final List<MealRecipe>? recipes;

  /// Initial slider positions (0..1). Comfort here is the comfort weight.
  final double initialLazy;
  final double initialHealth;
  final double initialComfort;

  const MealPickerCard({
    super.key,
    this.recipes,
    this.initialLazy = MealScorer.defaultLazy,
    this.initialHealth = MealScorer.defaultHealth,
    this.initialComfort = MealScorer.defaultComfort,
  });

  @override
  State<MealPickerCard> createState() => _MealPickerCardState();
}

class _MealPickerCardState extends State<MealPickerCard> {
  static const _topN = 5;

  late double _lazy = widget.initialLazy;
  late double _health = widget.initialHealth;
  late double _comfort = widget.initialComfort;
  List<MealRecipe>? _recipes;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _recipes = widget.recipes;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_recipes == null && !_loading) {
      _loading = true;
      MealRecipeSource.load(DefaultAssetBundle.of(context)).then((loaded) {
        if (mounted) setState(() => _recipes = loaded);
      });
    }
  }

  List<RankedMeal> get _top => MealScorer.rank(
    _recipes ?? const [],
    lazy: _lazy,
    health: _health,
    comfort: _comfort,
  ).take(_topN).toList();

  Future<void> _log(RankedMeal meal) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => QuickAddBottomSheet(
        intakeType: MealTypeSuggester.suggestFromTime(DateTime.now()),
        day: DateTime.now(),
        initialTitle: meal.recipe.name,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final textTheme = Theme.of(context).textTheme;
    final top = _top;
    return Card(
      key: const Key('meal-picker-card'),
      margin: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing16,
        vertical: Dimens.spacing8,
      ),
      child: Padding(
        padding: const EdgeInsets.all(Dimens.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.mealPickerTitle, style: textTheme.titleMedium),
            Text(s.mealPickerHint, style: textTheme.bodySmall),
            const SizedBox(height: Dimens.spacing8),
            _SliderRow(
              keyName: 'laziness',
              label: s.mealPickerLazinessLabel,
              low: s.mealPickerLazinessLow,
              high: s.mealPickerLazinessHigh,
              value: _lazy,
              onChanged: (v) => setState(() => _lazy = v),
            ),
            _SliderRow(
              keyName: 'health',
              label: s.mealPickerHealthLabel,
              low: s.mealPickerHealthLow,
              high: s.mealPickerHealthHigh,
              value: _health,
              onChanged: (v) => setState(() => _health = v),
            ),
            // Left end is comfort, right end is goal; the scorer's comfort
            // weight is the mirror image of the slider position.
            _SliderRow(
              keyName: 'comfort',
              label: s.mealPickerComfortLabel,
              low: s.mealPickerComfortLow,
              high: s.mealPickerComfortHigh,
              value: 1 - _comfort,
              onChanged: (v) => setState(() => _comfort = 1 - v),
            ),
            const Divider(),
            if (_recipes != null && top.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Dimens.spacing8),
                child: Text(s.mealPickerEmpty),
              ),
            for (final meal in top)
              ListTile(
                key: Key('meal-picker-${meal.recipe.id}'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(meal.recipe.name),
                subtitle: Text(
                  meal.reason,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  s.mealPickerMinutes(meal.recipe.effortMin),
                  style: textTheme.labelLarge,
                ),
                onTap: () => _log(meal),
              ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String keyName;
  final String label;
  final String low;
  final String high;
  final double value;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.keyName,
    required this.label,
    required this.low,
    required this.high,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        Slider(
          key: Key('meal-picker-slider-$keyName'),
          value: value,
          semanticFormatterCallback: (_) => label,
          onChanged: onChanged,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: Text(low, style: small)),
              Flexible(
                child: Text(high, style: small, textAlign: TextAlign.end),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
