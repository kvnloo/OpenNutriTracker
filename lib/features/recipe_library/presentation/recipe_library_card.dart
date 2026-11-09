import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/recipe_library/data/recipe_extractor.dart';
import 'package:opennutritracker/features/recipe_library/data/recipe_library.dart';
import 'package:opennutritracker/features/recipe_library/data/share_receiver.dart';
import 'package:opennutritracker/features/recipe_library/data/youtube_page_client.dart';
import 'package:opennutritracker/features/recipe_library/domain/recipe_card.dart';
import 'package:opennutritracker/features/recipe_library/domain/shared_link.dart';
import 'package:opennutritracker/features/recipe_library/presentation/recipe_card_screen.dart';

/// Home card for shared recipes, and the place a share lands. A shared
/// YouTube link becomes a recipe card here and nowhere else: never a diary
/// row. Anything that is not a video link is left alone and said so.
class RecipeLibraryCard extends StatefulWidget {
  final Future<RecipeLibrary> Function() openLibrary;
  final ShareReceiver receiver;
  final YoutubePageClient? pages;
  final RecipeExtractor? extractor;

  RecipeLibraryCard({
    super.key,
    this.openLibrary = RecipeLibrary.open,
    ShareReceiver? receiver,
    this.pages,
    this.extractor,
  }) : receiver = receiver ?? PlatformShareReceiver();

  @override
  State<RecipeLibraryCard> createState() => _RecipeLibraryCardState();
}

class _RecipeLibraryCardState extends State<RecipeLibraryCard>
    with WidgetsBindingObserver {
  RecipeLibrary? _library;
  List<RecipeCard> _cards = const [];
  String? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh().then((_) => _checkShare());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkShare();
  }

  Future<void> _refresh() async {
    try {
      final lib = _library ??= await widget.openLibrary();
      final cards = await lib.all();
      if (mounted) setState(() => _cards = cards);
    } catch (_) {
      // No library is the same as no recipes.
    }
  }

  Future<void> _checkShare() async {
    final shared = await widget.receiver.consume();
    if (shared == null || _busy || !mounted) return;
    final id = SharedLink.youtubeId(shared);
    if (id == null) {
      setState(() => _status = 'That share was not a YouTube link, so nothing was added.');
      return;
    }
    setState(() {
      _busy = true;
      _status = 'Reading the video…';
    });
    try {
      final info = await (widget.pages ?? YoutubePageClient()).fetch(id);
      if (mounted) setState(() => _status = 'Reading the recipe on your Studio…');
      final card = await (widget.extractor ?? RecipeExtractor()).extract(info);
      final lib = _library ??= await widget.openLibrary();
      await lib.add(card);
      await _refresh();
      if (!mounted) return;
      setState(() => _status = null);
      await _open(card);
    } on VideoFetchException catch (e) {
      if (mounted) setState(() => _status = '$e Nothing was added.');
    } catch (_) {
      if (mounted) setState(() => _status = 'Could not read that video. Nothing was added.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(RecipeCard c) async {
    final lib = _library;
    if (lib == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RecipeCardScreen(card: c, library: lib),
      ),
    );
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (_cards.isEmpty && _status == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing16,
        vertical: Dimens.spacing8,
      ),
      child: Padding(
        padding: const EdgeInsets.all(Dimens.spacing12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Recipes you shared', style: Theme.of(context).textTheme.titleMedium),
            if (_status != null)
              Padding(
                padding: const EdgeInsets.only(top: Dimens.spacing8),
                child: Text(_status!, key: const Key('recipe-library-status')),
              ),
            for (final c in _cards.take(3))
              ListTile(
                key: Key('recipe-library-${c.id}'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.menu_book),
                title: Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(c.channel),
                onTap: () => _open(c),
              ),
          ],
        ),
      ),
    );
  }
}
