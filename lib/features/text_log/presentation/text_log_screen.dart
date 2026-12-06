import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/features/add_meal/data/voice/speech_to_text_dictation_service.dart';
import 'package:opennutritracker/features/add_meal/domain/voice/dictation_service.dart';
import 'package:opennutritracker/features/add_meal/presentation/voice/voice_input_button.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/food_photo/domain/kcal_estimator.dart';
import 'package:opennutritracker/features/text_log/data/draft_inbox.dart';
import 'package:opennutritracker/features/text_log/domain/food_text_parser.dart';
import 'package:opennutritracker/features/text_log/domain/meal_draft.dart';

/// One box: type a meal in any words, or tap the mic and say it. The words
/// are read on the phone into draft items, each with its own median and 95%
/// range from the same model as the photo card.
///
/// Nothing is logged here. "Review and log" opens the Quick Add sheet filled
/// with the median, and the entry exists only after the tap on that sheet.
class TextLogScreen extends StatefulWidget {
  /// A draft from the inbox (z0live, later Hermes): its words are parsed on
  /// open and the draft is retired only when Kevin logs it.
  final MealDraft? draft;
  final DraftInbox? inbox;

  /// Replaces the platform recognizer (tests).
  final DictationService? dictation;

  const TextLogScreen({super.key, this.draft, this.inbox, this.dictation});

  @override
  State<TextLogScreen> createState() => _TextLogScreenState();
}

class _TextLogScreenState extends State<TextLogScreen> {
  final _controller = TextEditingController();
  final _voice = GlobalKey<VoiceInputButtonState>();

  /// Dictation stays on the phone: no fallback to a vendor's servers.
  late final DictationService _dictation =
      widget.dictation ?? SpeechToTextDictationService(null, true);

  ParsedMeal? _meal;
  final _removed = <int>{};

  @override
  void initState() {
    super.initState();
    final d = widget.draft;
    if (d != null) {
      _controller.text = d.meal == null ? d.text : '${d.meal}: ${d.text}';
      _parse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _parse() {
    setState(() {
      _removed.clear();
      _meal = FoodTextParser.parse(_controller.text);
    });
  }

  /// What is left after Kevin removed rows, re-read as one estimator.
  ParsedMeal get _kept {
    final m = _meal!;
    return ParsedMeal(
      meal: m.meal,
      foods: [
        for (var i = 0; i < m.foods.length; i++)
          if (!_removed.contains(i)) m.foods[i],
      ],
      unread: m.unread,
    );
  }

  IntakeTypeEntity get _intakeType {
    final name = _meal?.meal ?? widget.draft?.meal;
    for (final t in IntakeTypeEntity.values) {
      if (t.name == name) return t;
    }
    return MealTypeSuggester.suggestFromTime(DateTime.now());
  }

  Future<void> _log() {
    final kept = _kept;
    final names = kept.foods.map((f) => f.item.name).toList();
    final title = names.length > 3
        ? '${names.take(3).join(', ')} +${names.length - 3}'
        : names.join(', ');
    final draft = widget.draft;
    final inbox = widget.inbox;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => QuickAddBottomSheet(
        intakeType: _intakeType,
        day: DateTime.now(),
        initialTitle: title,
        initialEnergyKcal: kept.estimator.range.median,
        // One confirm, one place: logging a drafted meal retires it, and
        // logging by typing retires any waiting draft of the same meal, so
        // Hermes and the app never leave two rows to confirm.
        onLogged: inbox == null
            ? null
            : () {
                if (draft != null) inbox.markConfirmed(draft);
                inbox.retireMatching(_controller.text);
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Log by typing or speaking')),
      body: ListView(
        key: const Key('text-log-body'),
        padding: const EdgeInsets.all(Dimens.spacing16),
        children: [
          Text(
            'Read on this phone. Your words and voice are not sent anywhere.',
            key: const Key('text-log-where'),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: Dimens.spacing8),
          if (widget.draft != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Dimens.spacing8),
              child: Text(
                'Draft from ${widget.draft!.source}. Check it, then confirm.',
                key: const Key('text-log-draft-banner'),
                style: theme.textTheme.titleSmall,
              ),
            ),
          TextField(
            key: const Key('text-log-input'),
            controller: _controller,
            minLines: 2,
            maxLines: 5,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: 'two eggs, toast with butter, half an avocado',
              border: const OutlineInputBorder(),
              suffixIcon: VoiceInputButton(
                key: _voice,
                controller: _controller,
                service: _dictation,
                onDictated: (_) => _parse(),
              ),
            ),
            onSubmitted: (_) => _parse(),
          ),
          const SizedBox(height: Dimens.spacing8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              key: const Key('text-log-parse'),
              onPressed: () async {
                await _voice.currentState?.cancel();
                _parse();
              },
              child: const Text('Read it'),
            ),
          ),
          Text(
            'No offline speech pack? The mic then does nothing rather than '
            'send your voice to a server. Typing always works.',
            style: theme.textTheme.bodySmall,
          ),
          if (_meal != null) ..._result(theme),
        ],
      ),
    );
  }

  List<Widget> _result(ThemeData theme) {
    final all = _meal!;
    final kept = _kept;
    final widgets = <Widget>[];
    if (all.foods.isEmpty) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(top: Dimens.spacing12),
          child: Text(
            'No food recognised. Try "two eggs and a cup of rice".',
            key: const Key('text-log-empty'),
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }
    if (kept.foods.isNotEmpty) {
      final r = kept.estimator.range;
      final next = kept.estimator.nextMeasurement;
      widgets.add(
        Card(
          key: const Key('text-log-total-card'),
          margin: const EdgeInsets.only(top: Dimens.spacing12),
          child: Padding(
            padding: const EdgeInsets.all(Dimens.spacing16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${r.median.round()} kcal'
                  '${all.meal == null ? '' : ' · ${all.meal}'}',
                  key: const Key('text-log-median'),
                  style: theme.textTheme.headlineMedium,
                ),
                Text(
                  '95% range ${r.low.round()}–${r.high.round()} kcal',
                  key: const Key('text-log-range'),
                  style: theme.textTheme.titleMedium,
                ),
                Text(
                  'Estimated from your words. Amounts you gave narrow it.',
                  style: theme.textTheme.bodySmall,
                ),
                if (next != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Dimens.spacing8),
                    child: Text(
                      'Next: weigh the ${next.itemName.toLowerCase()}; '
                      'range drops ~${next.dropPercent}%.',
                      key: const Key('text-log-next'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    for (var i = 0; i < all.foods.length; i++) {
      if (_removed.contains(i)) continue;
      widgets.add(_itemRow(theme, i, all.foods[i]));
    }
    if (all.unread.isNotEmpty) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(top: Dimens.spacing12),
          child: Text(
            'Not recognised, left out: ${all.unread.join('; ')}',
            key: const Key('text-log-unread'),
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }
    if (kept.foods.isNotEmpty) {
      widgets
        ..add(const SizedBox(height: Dimens.spacing12))
        ..add(
          FilledButton(
            key: const Key('text-log-log'),
            onPressed: _log,
            child: const Text('Review and log'),
          ),
        )
        ..add(
          Padding(
            padding: const EdgeInsets.only(top: Dimens.spacing8),
            child: Text(
              'Nothing is logged until you confirm on the next sheet.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        );
    }
    return widgets;
  }

  Widget _itemRow(ThemeData theme, int i, ParsedFood f) {
    final r = f.range;
    final how = f.portionGuessed
        ? 'one serving guessed'
        : switch (f.measurement!.kind) {
            MeasurementKind.grams => 'weight given',
            MeasurementKind.count => 'count given',
            MeasurementKind.cup => 'cups given',
            MeasurementKind.spoon => 'spoons given',
            MeasurementKind.plateShare => 'share given',
          };
    return Card(
      key: Key('text-log-item-$i'),
      margin: const EdgeInsets.only(top: Dimens.spacing8),
      child: ListTile(
        title: Text('${f.item.name}  ·  ${r.median.round()} kcal'),
        subtitle: Text(
          '95% range ${r.low.round()}–${r.high.round()} kcal\n'
          '"${f.source}" · ~${f.item.massG.round()} g · $how',
        ),
        isThreeLine: true,
        trailing: IconButton(
          key: Key('text-log-remove-$i'),
          icon: const Icon(Icons.close),
          tooltip: 'Remove',
          onPressed: () => setState(() => _removed.add(i)),
        ),
      ),
    );
  }
}
