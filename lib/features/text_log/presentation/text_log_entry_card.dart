import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/text_log/data/draft_inbox.dart';
import 'package:opennutritracker/features/text_log/domain/meal_draft.dart';
import 'package:opennutritracker/features/text_log/presentation/text_log_screen.dart';

/// Home entry to typed or spoken logging. Also lists drafts waiting in the
/// inbox (from z0live), each one tap from the confirm screen.
class TextLogEntryCard extends StatefulWidget {
  /// Replaced in tests.
  final Future<DraftInbox?> Function() openInbox;

  const TextLogEntryCard({super.key, this.openInbox = DraftInbox.open});

  @override
  State<TextLogEntryCard> createState() => _TextLogEntryCardState();
}

class _TextLogEntryCardState extends State<TextLogEntryCard> {
  DraftInbox? _inbox;
  List<MealDraft> _drafts = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final inbox = await widget.openInbox();
      final drafts = inbox == null ? <MealDraft>[] : await inbox.pending();
      if (mounted) {
        setState(() {
          _inbox = inbox;
          _drafts = drafts;
        });
      }
    } catch (_) {
      // No inbox is the same as no drafts.
    }
  }

  Future<void> _open({MealDraft? draft}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TextLogScreen(draft: draft, inbox: _inbox),
      ),
    );
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final d in _drafts)
          Card(
            margin: const EdgeInsets.symmetric(
              horizontal: Dimens.spacing16,
              vertical: Dimens.spacing8,
            ),
            child: ListTile(
              key: Key('text-log-pending-${d.id}'),
              leading: const Icon(Icons.pending_actions),
              title: Text(
                d.meal == null
                    ? 'Draft from ${d.source}'
                    : 'Draft ${d.meal} from ${d.source}',
              ),
              subtitle: Text(
                d.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                key: Key('text-log-dismiss-${d.id}'),
                icon: const Icon(Icons.close),
                tooltip: 'Dismiss draft',
                onPressed: () async {
                  await _inbox?.dismiss(d);
                  await _refresh();
                },
              ),
              onTap: () => _open(draft: d),
            ),
          ),
        Card(
          margin: const EdgeInsets.symmetric(
            horizontal: Dimens.spacing16,
            vertical: Dimens.spacing8,
          ),
          child: ListTile(
            key: const Key('text-log-entry'),
            leading: const Icon(Icons.mic),
            title: const Text('Log by typing or speaking'),
            subtitle: const Text(
              'Say it any way: "two eggs, toast with butter". Read on this phone.',
            ),
            onTap: () => _open(),
          ),
        ),
      ],
    );
  }
}
