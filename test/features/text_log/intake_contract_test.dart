import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/text_log/data/draft_inbox.dart';
import 'package:opennutritracker/features/text_log/domain/meal_draft.dart';

String _file(
  String id,
  String source,
  String text, {
  int v = 2,
  String status = 'draft',
  String created = '2026-12-05T12:00:00-06:00',
  String extra = '',
}) =>
    '{"v":$v,"id":"$id","source":"$source","text":"$text","meal":"lunch",'
    '"created":"$created","status":"$status"$extra}';

void main() {
  late Directory tmp;
  late DraftInbox inbox;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('intake');
    inbox = DraftInbox(Directory('${tmp.path}/meal-inbox'));
    await inbox.dir.create();
  });
  tearDown(() => tmp.delete(recursive: true));

  Future<void> put(String id, String body) =>
      File('${inbox.dir.path}/$id.json').writeAsString(body);

  test('the key matches the vectors limitless tests against', () {
    final groups =
        jsonDecode(File('test/fixtures/intake_keys.json').readAsStringSync())
            as List;
    for (final g in groups) {
      for (final t in g['texts'] as List) {
        expect(MealDraft.normKey(t as String), g['key'], reason: t);
      }
    }
  });

  test('v1 (z0live) and v2 files both read; v3, confirmed and bad ranges do not', () {
    expect(MealDraft.tryParse(_file('a', 'z0live', 'two eggs', v: 1)), isNotNull);
    expect(MealDraft.tryParse(_file('a', 'hermes', 'two eggs')), isNotNull);
    expect(MealDraft.tryParse(_file('a', 'hermes', 'two eggs', v: 3)), isNull);
    expect(
      MealDraft.tryParse(_file('a', 'hermes', 'two eggs', status: 'confirmed')),
      isNull,
    );
    expect(
      MealDraft.tryParse(
        _file('a', 'hermes', 'eggs', extra: ',"kcal_lo":500,"kcal_hi":100'),
      ),
      isNull,
    );
    expect(
      MealDraft.tryParse(_file('a', 'hermes', 'eggs', extra: ',"kcal_lo":100')),
      isNull,
    );
    final ranged = MealDraft.tryParse(
      _file('a', 'share', 'pasta', extra: ',"kcal_lo":400,"kcal_hi":700,"photo":"p/1.jpg"'),
    )!;
    expect((ranged.kcalLow, ranged.kcalHigh, ranged.photo), (400, 700, 'p/1.jpg'));
  });

  test('the same meal from Hermes and from z0live shows as one draft with both sources', () async {
    await put('20261205T120000-aa11', _file('20261205T120000-aa11', 'hermes', 'Two eggs, toast with butter'));
    await put(
      '20261205T120100-bb22',
      _file('20261205T120100-bb22', 'z0live', 'I had butter, toast and 2 eggs', v: 1, created: '2026-12-05T12:01:00-06:00'),
    );
    final p = await inbox.pending();
    expect(p, hasLength(1));
    expect(p.single.allSources, ['hermes', 'z0live']);
  });

  test('a different meal, or the same meal a day later, is its own draft', () async {
    await put('a1', _file('a1', 'hermes', 'two eggs'));
    await put('a2', _file('a2', 'hermes', 'a banana'));
    await put('a3', _file('a3', 'hermes', 'two eggs', created: '2026-12-06T12:00:00-06:00'));
    expect(await inbox.pending(), hasLength(3));
  });

  test('add merges into a waiting draft instead of writing a second file', () async {
    await put('a1', _file('a1', 'hermes', 'two eggs, toast'));
    final got = await inbox.add(
      MealDraft(id: 'a2', source: 'app', text: 'toast and two eggs', created: DateTime.parse('2026-12-05T12:05:00-06:00')),
    );
    expect(got.id, 'a1');
    expect(got.allSources, ['hermes', 'app']);
    expect(inbox.dir.listSync().whereType<File>(), hasLength(1));
  });

  test('typing the meal in the app and confirming retires the Hermes draft: one row, not two', () async {
    await put('a1', _file('a1', 'hermes', 'two eggs, toast with butter', created: DateTime.now().toIso8601String()));
    expect(await inbox.pending(), hasLength(1));
    expect(await inbox.retireMatching('toast with butter and two eggs'), 1);
    expect(await inbox.pending(), isEmpty);
    expect(File('${inbox.dir.path}/done/a1.json').existsSync(), isTrue);
  });

  test('a file written by limitless_meal_draft, then the same meal typed in the app: one draft', () async {
    // test/fixtures/hermes_draft.json is the real output of limitless
    // meal_intake.make_draft ("two eggs, toast with butter", source hermes).
    final raw = File('test/fixtures/hermes_draft.json').readAsStringSync();
    final hermes = MealDraft.tryParse(raw)!;
    await put(hermes.id, raw);
    final got = await inbox.add(
      MealDraft(id: 'app-1', source: 'app', text: 'Toast with butter and two eggs', created: hermes.created),
    );
    expect(got.id, hermes.id);
    final pending = await inbox.pending();
    expect(pending, hasLength(1));
    expect(pending.single.allSources, ['hermes', 'app']);
    expect(pending.single.key, hermes.key);
  });

  test('a recipe_link is never a meal draft', () async {
    await put(
      'r1',
      _file('r1', 'hermes', 'vegan meal prep', extra: ',"kind":"recipe_link","url":"https://youtu.be/cgJqkRD_KgI"'),
    );
    expect(await inbox.pending(), isEmpty);
    expect(await inbox.pendingLinks(), hasLength(1));
  });
}
