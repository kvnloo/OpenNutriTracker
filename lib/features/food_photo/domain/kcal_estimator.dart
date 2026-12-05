import 'dart:math' as math;

/// How Kevin pinned one item's mass down. Each kind replaces the photo's wide
/// mass guess with a narrow one; the spread says how well that kind of
/// measurement pins the mass (a scale beats a cup beats "half the plate").
enum MeasurementKind {
  grams(0.03),
  count(0.10),
  cup(0.12),
  spoon(0.15),
  plateShare(0.25);

  /// Log-space spread of the mass after this measurement.
  final double sigma;
  const MeasurementKind(this.sigma);
}

/// A typed measurement for one item. [value] is in the kind's own unit
/// (grams, pieces, cups, spoons, or a plate fraction such as 0.5).
class Measurement {
  final MeasurementKind kind;
  final double value;
  const Measurement(this.kind, this.value);
}

/// One food seen in the photo: a mass and an energy density, each a
/// log-normal belief (median and log-space spread).
class FoodItemEstimate {
  final String name;
  final double massG;
  final double massSigma;
  final double kcalPerG;
  final double densitySigma;

  /// Grams in one piece, one cup, one tablespoon, and a full plate of this
  /// food. The vision model may supply them; the defaults suit most foods.
  final double? gramsPerCount;
  final double gramsPerCup;
  final double gramsPerSpoon;
  final double fullPlateG;

  const FoodItemEstimate({
    required this.name,
    required this.massG,
    required this.kcalPerG,
    this.massSigma = 0.35,
    this.densitySigma = 0.20,
    this.gramsPerCount,
    this.gramsPerCup = 200,
    this.gramsPerSpoon = 12,
    this.fullPlateG = 450,
  });

  /// Mass in grams that [m] implies for this item, or null when it cannot
  /// (a count with no known piece weight).
  double? massFor(Measurement m) {
    if (!m.value.isFinite || m.value <= 0) return null;
    switch (m.kind) {
      case MeasurementKind.grams:
        return m.value;
      case MeasurementKind.count:
        final per = gramsPerCount;
        return per == null ? null : m.value * per;
      case MeasurementKind.cup:
        return m.value * gramsPerCup;
      case MeasurementKind.spoon:
        return m.value * gramsPerSpoon;
      case MeasurementKind.plateShare:
        return m.value * fullPlateG;
    }
  }
}

/// A 95% interval with its median, in kcal.
class KcalRange {
  final double low;
  final double median;
  final double high;
  const KcalRange(this.low, this.median, this.high);

  double get width => high - low;
}

/// The one measurement that would narrow the range most.
class NextMeasurement {
  final int itemIndex;
  final String itemName;

  /// Share of the current range width that weighing it would remove,
  /// rounded to the nearest 5 percent.
  final int dropPercent;
  const NextMeasurement(this.itemIndex, this.itemName, this.dropPercent);
}

/// kcal = sum over items of mass x energy density, with each factor a
/// log-normal belief. The range comes from a fixed-seed Monte Carlo, so the
/// same inputs always give the same numbers, and the same random draws are
/// reused when a belief narrows (so a narrower belief cannot widen the range
/// by sampling luck).
class KcalEstimator {
  static const draws = 6000;
  static const _tightMassSigma = 0.03;

  final List<FoodItemEstimate> items;
  final Map<int, Measurement> measurements;

  const KcalEstimator(this.items, {this.measurements = const {}});

  KcalEstimator withMeasurement(int index, Measurement? m) {
    final next = Map<int, Measurement>.of(measurements);
    if (m == null) {
      next.remove(index);
    } else {
      next[index] = m;
    }
    return KcalEstimator(items, measurements: next);
  }

  /// Whether item [i] has a usable measurement pinning its mass.
  bool isMeasured(int i) {
    final m = measurements[i];
    return m != null && items[i].massFor(m) != null;
  }

  static List<List<double>> _normals(int seed) {
    final rng = math.Random(seed);
    return List.generate(2, (_) {
      return List.generate(draws, (_) {
        // Box-Muller.
        final u1 = 1 - rng.nextDouble();
        final u2 = rng.nextDouble();
        return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
      });
    });
  }

  KcalRange _range({int? weighIndex}) {
    final totals = List<double>.filled(draws, 0);
    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      var mass = it.massG;
      var sMass = it.massSigma;
      final m = measurements[i];
      final measured = m == null ? null : it.massFor(m);
      if (m != null && measured != null) {
        mass = measured;
        sMass = m.kind.sigma;
      }
      if (weighIndex == i) sMass = _tightMassSigma;
      final z = _normals(7919 + i * 104729);
      for (var d = 0; d < draws; d++) {
        totals[d] +=
            mass *
            math.exp(sMass * z[0][d]) *
            it.kcalPerG *
            math.exp(it.densitySigma * z[1][d]);
      }
    }
    totals.sort();
    double q(double p) => totals[((draws - 1) * p).round()];
    return KcalRange(q(0.025), q(0.5), q(0.975));
  }

  /// The median and 95% interval for the whole plate.
  KcalRange get range => _range();

  /// The unmeasured item whose weighing would shrink the range most, or null
  /// when every item is already measured or no weighing would help.
  NextMeasurement? get nextMeasurement {
    final now = range.width;
    if (now <= 0) return null;
    NextMeasurement? best;
    var bestDrop = 0.0;
    for (var i = 0; i < items.length; i++) {
      if (isMeasured(i)) continue;
      final drop = (now - _range(weighIndex: i).width) / now;
      if (drop > bestDrop) {
        bestDrop = drop;
        best = NextMeasurement(
          i,
          items[i].name,
          ((drop * 100) / 5).round() * 5,
        );
      }
    }
    return best == null || best.dropPercent <= 0 ? null : best;
  }
}
