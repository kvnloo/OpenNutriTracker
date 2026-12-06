import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/meal_picker/data/meal_recipe_source.dart';
import 'package:opennutritracker/features/recipe_library/data/recipe_library.dart';
import 'package:opennutritracker/features/recipe_library/domain/recipe_card.dart';
import 'package:opennutritracker/features/text_log/data/draft_inbox.dart';
import 'package:opennutritracker/features/text_log/domain/meal_draft.dart';
import 'package:opennutritracker/features/text_log/presentation/text_log_screen.dart';

/// One recipe in the library. It is not a diary row. "I ate this" makes a
/// draft from the recipe and opens the confirm screen; nothing is logged
/// until Kevin taps there.
class RecipeCardScreen extends StatefulWidget {
  final RecipeCard card;
  final RecipeLibrary library;
  final Future<DraftInbox?> Function() openInbox;

  const RecipeCardScreen({
    super.key,
    required this.card,
    required this.library,
    this.openInbox = DraftInbox.open,
  });

  @override
  State<RecipeCardScreen> createState() => _RecipeCardScreenState();
}

class _RecipeCardScreenState extends State<RecipeCardScreen> {
  String? _placed;

  @override
  void initState() {
    super.initState();
    _place();
  }

  Future<void> _place() async {
    try {
      final corpus = await MealRecipeSource.load(DefaultAssetBundle.of(context));
      final at = RecipeLibrary.placeAmong(widget.card, corpus);
      if (!mounted) return;
      setState(() {
        _placed = widget.card.toMealRecipe() == null
            ? 'Not scored: the recipe text was not enough to judge it.'
            : at == null
            ? 'Not in today\'s picks with your sliders.'
            : 'Would rank ${at.rank} of ${at.of} with your sliders.';
      });
    } catch (_) {
      // The corpus is optional context for the card.
    }
  }

  Future<void> _ateThis() async {
    final c = widget.card;
    final inbox = await widget.openInbox();
    if (inbox == null || !mounted) return;
    final now = DateTime.now();
    final draft = await inbox.add(
      MealDraft(
        id: '${_stamp(now)}-yt${c.id.substring(0, 4).replaceAll(RegExp(r'[^A-Za-z0-9]'), 'x')}',
        source: 'share',
        sources: const ['share'],
        text: c.draftText,
        created: now,
        url: c.url,
      ),
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TextLogScreen(draft: draft, inbox: inbox),
      ),
    );
  }

  static String _stamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}T${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.card;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Recipe')),
      body: ListView(
        key: const Key('recipe-card-body'),
        padding: const EdgeInsets.all(Dimens.spacing16),
        children: [
          Text(c.title, style: theme.textTheme.titleLarge),
          if (c.channel.isNotEmpty) Text(c.channel),
          const SizedBox(height: Dimens.spacing8),
          Text(
            'Read from the ${c.basis} on this network, not sent to any hosted model. '
            'Not in your diary.',
            key: const Key('recipe-card-where'),
            style: theme.textTheme.bodySmall,
          ),
          if (_placed != null) ...[
            const SizedBox(height: Dimens.spacing8),
            Text(_placed!, key: const Key('recipe-card-place')),
          ],
          const SizedBox(height: Dimens.spacing16),
          if (c.ingredients.isEmpty)
            Text(
              'No ingredients were read (${c.basis}). The video text did not '
              'list them or the model was not reachable. Open the video for the recipe.',
              key: const Key('recipe-card-empty'),
            )
          else ...[
            Text('Ingredients', style: theme.textTheme.titleMedium),
            for (final i in c.ingredients) Text('• $i'),
          ],
          if (c.steps.isNotEmpty) ...[
            const SizedBox(height: Dimens.spacing16),
            Text('Steps', style: theme.textTheme.titleMedium),
            for (var n = 0; n < c.steps.length; n++)
              Text('${n + 1}. ${c.steps[n]}'),
          ],
          const SizedBox(height: Dimens.spacing24),
          FilledButton.icon(
            key: const Key('recipe-card-ate'),
            onPressed: _ateThis,
            icon: const Icon(Icons.restaurant),
            label: const Text('I ate this'),
          ),
          const SizedBox(height: Dimens.spacing8),
          Text(
            'Makes a draft you confirm on the next screen. Nothing is logged yet.',
            style: theme.textTheme.bodySmall,
          ),
          TextButton(
            key: const Key('recipe-card-remove'),
            onPressed: () async {
              final nav = Navigator.of(context);
              await widget.library.remove(c.id);
              nav.pop();
            },
            child: const Text('Remove from library'),
          ),
        ],
      ),
    );
  }
}
