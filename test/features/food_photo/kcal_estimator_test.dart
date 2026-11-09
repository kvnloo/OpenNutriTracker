import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opennutritracker/features/food_photo/data/food_vision_client.dart';
import 'package:opennutritracker/features/food_photo/domain/kcal_estimator.dart';
import 'package:opennutritracker/features/food_photo/domain/local_endpoint_policy.dart';

/// The sample plate: what the vision model is shown to return for one photo.
const samplePlate = [
  FoodItemEstimate(name: 'Rice', massG: 220, kcalPerG: 1.3),
  FoodItemEstimate(
    name: 'Chicken',
    massG: 120,
    kcalPerG: 1.65,
    gramsPerCount: 60,
  ),
  FoodItemEstimate(name: 'Broccoli', massG: 80, kcalPerG: 0.35),
];

void main() {
  group('KcalEstimator', () {
    test('photo alone gives a wide 95% range around the median', () {
      final r = const KcalEstimator(samplePlate).range;
      expect(r.low, lessThan(r.median));
      expect(r.median, lessThan(r.high));
      // The median sits near sum(mass x density) = 286 + 198 + 28.
      expect(r.median, closeTo(512, 60));
      expect(r.width / r.median, greaterThan(0.6));
    });

    test('same inputs give the same numbers', () {
      final a = const KcalEstimator(samplePlate).range;
      final b = const KcalEstimator(samplePlate).range;
      expect(a.low, b.low);
      expect(a.high, b.high);
    });

    test('a typed weight on the rice strictly narrows the range', () {
      final base = const KcalEstimator(samplePlate);
      final before = base.range;
      final after = base
          .withMeasurement(0, const Measurement(MeasurementKind.grams, 150))
          .range;
      expect(after.width, lessThan(before.width));
      // Rice is the biggest source of spread, so it should drop well over 10%.
      expect(1 - after.width / before.width, greaterThan(0.10));
      // Measured mass moves the median with it: 150 g, not the 220 g guess.
      expect(after.median, lessThan(before.median));
    });

    test('each added measurement narrows further', () {
      var e = const KcalEstimator(samplePlate);
      var width = e.range.width;
      for (final (i, g) in [(0, 150.0), (1, 110.0), (2, 70.0)]) {
        e = e.withMeasurement(i, Measurement(MeasurementKind.grams, g));
        expect(e.range.width, lessThan(width));
        width = e.range.width;
      }
    });

    test('a scale beats a cup beats half the plate', () {
      double w(Measurement m) =>
          const KcalEstimator(samplePlate).withMeasurement(0, m).range.width;
      final scale = w(const Measurement(MeasurementKind.grams, 150));
      final cup = w(const Measurement(MeasurementKind.cup, 0.75));
      final plate = w(const Measurement(MeasurementKind.plateShare, 0.33));
      expect(scale, lessThan(cup));
      expect(cup, lessThan(plate));
    });

    test(
      'counts and spoons convert; a count without a piece weight does not',
      () {
        const chicken = FoodItemEstimate(
          name: 'Chicken',
          massG: 120,
          kcalPerG: 1.65,
          gramsPerCount: 60,
        );
        expect(
          chicken.massFor(const Measurement(MeasurementKind.count, 2)),
          120,
        );
        expect(
          chicken.massFor(const Measurement(MeasurementKind.spoon, 2)),
          24,
        );
        expect(
          chicken.massFor(const Measurement(MeasurementKind.plateShare, 0.5)),
          225,
        );
        expect(
          samplePlate[0].massFor(const Measurement(MeasurementKind.count, 2)),
          isNull,
        );
        // Unusable measurements are ignored, not guessed.
        final e = const KcalEstimator(
          samplePlate,
        ).withMeasurement(0, const Measurement(MeasurementKind.count, 2));
        expect(e.isMeasured(0), isFalse);
        expect(e.range.width, const KcalEstimator(samplePlate).range.width);
      },
    );

    test('names the item whose weighing narrows the range most', () {
      final next = const KcalEstimator(samplePlate).nextMeasurement!;
      expect(next.itemName, 'Rice');
      expect(next.dropPercent, inInclusiveRange(10, 60));
      expect(next.dropPercent % 5, 0);
      // After the rice is weighed, the advice moves on.
      final after = const KcalEstimator(samplePlate)
          .withMeasurement(0, const Measurement(MeasurementKind.grams, 150))
          .nextMeasurement!;
      expect(after.itemName, 'Chicken');
    });

    test('no advice once everything is weighed', () {
      var e = const KcalEstimator(samplePlate);
      for (var i = 0; i < 3; i++) {
        e = e.withMeasurement(i, const Measurement(MeasurementKind.grams, 100));
      }
      expect(e.nextMeasurement, isNull);
    });
  });

  group('LocalEndpointPolicy', () {
    test('accepts this device, LAN and tailnet; refuses public hosts', () {
      for (final ok in [
        'http://localhost:8765',
        'http://127.0.0.1:8765',
        'http://<private:lan-ipv4>:8765',
        'http://<private:lan-ipv4>:8765',
        'http://<private:lan-ipv4>',
        'http://<private:tailnet-ipv4>:8765',
        'http://<private:host-name>:8765',
        'http://<private:host-name>:8765',
      ]) {
        expect(LocalEndpointPolicy.isLocal(Uri.parse(ok)), isTrue, reason: ok);
      }
      for (final bad in [
        'https://api.openai.com',
        'https://generativelanguage.googleapis.com',
        'http://8.8.8.8',
        'http://100.200.1.1',
        'http://172.32.0.1',
        'ftp://localhost',
      ]) {
        expect(
          LocalEndpointPolicy.isLocal(Uri.parse(bad)),
          isFalse,
          reason: bad,
        );
      }
    });

    test(
      'the client refuses a hosted address without sending anything',
      () async {
        var sent = false;
        final client = StudioMlxVisionClient(
          url: 'https://api.openai.com',
          client: MockClient((_) async {
            sent = true;
            return http.Response('{}', 200);
          }),
        );
        await expectLater(
          client.analyse(Uint8List.fromList([1, 2, 3])),
          throwsA(isA<FoodVisionException>()),
        );
        expect(sent, isFalse);
      },
    );
  });

  group('StudioMlxVisionClient.parseReply', () {
    String reply(String content) => jsonEncode({
      'choices': [
        {
          'message': {'content': content},
        },
      ],
    });

    test('reads fenced JSON and drops unusable items', () {
      final items = StudioMlxVisionClient.parseReply(
        reply(
          '```json\n{"items":['
          '{"name":"rice","grams":200,"kcal_per_g":1.3,"grams_per_cup":180},'
          '{"name":"mystery","grams":null,"kcal_per_g":1},'
          '{"name":"oil","grams":10,"kcal_per_g":99}'
          ']}\n```',
        ),
      );
      expect(items, hasLength(1));
      expect(items.single.name, 'rice');
      expect(items.single.gramsPerCup, 180);
    });

    test(
      'a missing density falls back to a typical value; unknown foods drop',
      () {
        final items = StudioMlxVisionClient.parseReply(
          reply(
            '{"items":['
            '{"name":"sweet potato slice","grams":150,"kcal_per_g":null},'
            '{"name":"zorblax","grams":80,"kcal_per_g":null}'
            ']}',
          ),
        );
        expect(items, hasLength(1));
        expect(items.single.kcalPerG, 0.9);
        expect(items.single.densitySigma, greaterThan(0.20));
      },
    );

    test('live: the Studio MLX model reads the sample photo', () async {
      final url = Platform.environment['FOOD_VISION_LIVE_URL'];
      if (url == null) return;
      final photo = File('test/features/food_photo/sample_plate.jpg');
      final items = await StudioMlxVisionClient(
        url: url,
      ).analyse(photo.readAsBytesSync());
      // ignore: avoid_print
      print(
        'LIVE ${items.map((i) => '${i.name} ${i.massG.round()}g @${i.kcalPerG}').join(' | ')}',
      );
      expect(items.length, greaterThanOrEqualTo(2));
    });

    test('garbage gives no items, never invented ones', () {
      expect(StudioMlxVisionClient.parseReply('not json'), isEmpty);
      expect(StudioMlxVisionClient.parseReply(reply('I see food.')), isEmpty);
    });

    test(
      'posts the photo to the local endpoint and parses the answer',
      () async {
        late Uri seen;
        final client = StudioMlxVisionClient(
          url: 'http://<private:tailnet-ipv4>:8765',
          client: MockClient((req) async {
            seen = req.url;
            return http.Response(
              reply('{"items":[{"name":"egg","grams":50,"kcal_per_g":1.5}]}'),
              200,
            );
          }),
        );
        final items = await client.analyse(Uint8List.fromList([1, 2, 3]));
        expect(seen.path, '/v1/chat/completions');
        expect(items.single.name, 'egg');
        expect(client.where, contains('Studio'));
        expect(client.where, contains('not sent to any hosted model'));
      },
    );
  });
}
