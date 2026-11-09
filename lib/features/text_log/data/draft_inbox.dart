import 'dart:convert';
import 'dart:io';

import 'package:opennutritracker/features/text_log/domain/meal_draft.dart';
// ignore: depend_on_referenced_packages
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The folder drafts arrive in: `<app external files>/meal-inbox/`. A
/// plain folder, no server and no listener. On Android that path is
/// `/sdcard/Android/data/<package>/files/meal-inbox/`, which the Studio's
/// existing adb access to the phone can write to.
///
/// Every entry point lands here: z0live, Hermes and z0code push files over
/// adb; the app's own share sheet and "I ate this" button call [add].
/// Reading never logs anything. A draft leaves the inbox only when Kevin
/// confirms it (moved to `done/`) or dismisses it (deleted).
class DraftInbox {
  final Directory dir;
  DraftInbox(this.dir);

  static Future<DraftInbox?> open() async {
    final base =
        await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    return DraftInbox(Directory(p.join(base.path, 'meal-inbox')));
  }

  Future<List<MealDraft>> _all() async {
    if (!await dir.exists()) return const [];
    final out = <MealDraft>[];
    await for (final e in dir.list(followLinks: false)) {
      if (e is! File || !e.path.endsWith('.json')) continue;
      try {
        if (await e.length() > 8192) continue;
        final d = MealDraft.tryParse(await e.readAsString());
        // The file name must be the id, so a draft cannot be shadowed.
        if (d != null && p.basenameWithoutExtension(e.path) == d.id) {
          out.add(d);
        }
      } on FileSystemException {
        continue;
      }
    }
    out.sort(
      (a, b) => (a.created ?? DateTime(0)).compareTo(b.created ?? DateTime(0)),
    );
    return out;
  }

  /// Meal drafts, oldest first, one per meal: the same meal sent from two
  /// entry points inside [MealDraft.dedupeWindow] shows once, with both
  /// sources. Malformed files are skipped, not deleted.
  Future<List<MealDraft>> pending() async {
    final out = <MealDraft>[];
    for (final d in await _all()) {
      if (d.kind != 'meal') continue;
      final i = out.indexWhere((o) => _same(o, d));
      if (i < 0) {
        out.add(d);
      } else {
        final srcs = {...out[i].allSources, ...d.allSources}.toList();
        out[i] = out[i].withSources(srcs);
      }
    }
    return out;
  }

  /// Recipe links sent by an assistant (kind `recipe_link`): they go to the
  /// recipe library, never straight to the diary.
  Future<List<MealDraft>> pendingLinks() async => [
    for (final d in await _all())
      if (d.kind == 'recipe_link' && d.url != null) d,
  ];

  static bool _same(MealDraft a, MealDraft b) {
    if (a.key.isEmpty || a.key != b.key) return false;
    final ta = a.created, tb = b.created;
    if (ta == null || tb == null) return true;
    return ta.difference(tb).abs() <= MealDraft.dedupeWindow;
  }

  File _file(MealDraft d) => File(p.join(dir.path, '${d.id}.json'));

  /// Writes [d] as a new draft, unless the same meal is already waiting, in
  /// which case that draft gains [d]'s source and nothing new is written.
  /// Returns the draft now in the inbox.
  Future<MealDraft> add(MealDraft d) async {
    for (final old in await pending()) {
      if (_same(old, d)) {
        final merged = old.withSources({
          ...old.allSources,
          ...d.allSources,
        }.toList());
        await _write(merged);
        return merged;
      }
    }
    await _write(d);
    return d;
  }

  Future<void> _write(MealDraft d) async {
    await dir.create(recursive: true);
    final tmp = File(p.join(dir.path, '.${d.id}.new'));
    await tmp.writeAsString(jsonEncode(d.toJson()), flush: true);
    await tmp.rename(p.join(dir.path, '${d.id}.json'));
  }

  /// Kevin confirmed it: keep the record in `done/`.
  Future<void> markConfirmed(MealDraft d) async {
    final f = _file(d);
    if (!await f.exists()) return;
    final done = Directory(p.join(dir.path, 'done'));
    await done.create(recursive: true);
    await f.rename(p.join(done.path, '${d.id}.json'));
  }

  /// Kevin logged [text] by typing it in the app: any waiting draft of the
  /// same meal is that same meal, so it is retired with it (moved to `done/`)
  /// instead of waiting to be logged a second time.
  Future<int> retireMatching(String text) async {
    final probe = MealDraft(
      id: 'probe',
      source: 'app',
      text: text.trim().isEmpty ? '-' : text,
      created: DateTime.now(),
    );
    var n = 0;
    for (final d in await _all()) {
      if (d.kind == 'meal' && _same(d, probe)) {
        await markConfirmed(d);
        n++;
      }
    }
    return n;
  }

  Future<void> dismiss(MealDraft d) async {
    final f = _file(d);
    if (await f.exists()) await f.delete();
  }
}
