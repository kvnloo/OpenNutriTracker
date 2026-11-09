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

  /// Valid drafts, oldest first. Malformed files are skipped, not deleted.
  Future<List<MealDraft>> pending() async {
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

  File _file(MealDraft d) => File(p.join(dir.path, '${d.id}.json'));

  /// Kevin confirmed it: keep the record in `done/`.
  Future<void> markConfirmed(MealDraft d) async {
    final f = _file(d);
    if (!await f.exists()) return;
    final done = Directory(p.join(dir.path, 'done'));
    await done.create(recursive: true);
    await f.rename(p.join(done.path, '${d.id}.json'));
  }

  Future<void> dismiss(MealDraft d) async {
    final f = _file(d);
    if (await f.exists()) await f.delete();
  }
}
