import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/food_photo/data/food_vision_client.dart';
import 'package:opennutritracker/features/food_photo/domain/kcal_estimator.dart';

/// Picks a photo as JPEG bytes; null when cancelled.
typedef PhotoPicker = Future<Uint8List?> Function(ImageSource source);

Future<Uint8List?> pickPhotoWithImagePicker(ImageSource source) async {
  final f = await ImagePicker().pickImage(
    source: source,
    maxWidth: 1024,
    imageQuality: 80,
  );
  return f?.readAsBytes();
}

/// Photo -> median and 95% kcal range, narrowed by optional measurements.
///
/// Nothing is logged here. "Log" opens the Quick Add sheet filled in with the
/// median, and the entry exists only after the tap on that sheet.
class FoodPhotoScreen extends StatefulWidget {
  final FoodVisionClient? client;
  final PhotoPicker pickPhoto;

  /// Skips the picker (tests, previews): analyse these bytes on open.
  final Uint8List? initialPhoto;

  const FoodPhotoScreen({
    super.key,
    this.client,
    this.pickPhoto = pickPhotoWithImagePicker,
    this.initialPhoto,
  });

  @override
  State<FoodPhotoScreen> createState() => _FoodPhotoScreenState();
}

class _FoodPhotoScreenState extends State<FoodPhotoScreen> {
  late final FoodVisionClient _client =
      widget.client ?? StudioMlxVisionClient();
  Uint8List? _photo;
  KcalEstimator? _estimator;
  String? _error;
  bool _busy = false;
  bool _skipped = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialPhoto != null) _analyse(widget.initialPhoto!);
  }

  Future<void> _take(ImageSource source) async {
    final bytes = await widget.pickPhoto(source);
    if (bytes != null && mounted) await _analyse(bytes);
  }

  Future<void> _analyse(Uint8List bytes) async {
    setState(() {
      _photo = bytes;
      _busy = true;
      _error = null;
      _estimator = null;
      _skipped = false;
    });
    try {
      final items = await _client.analyse(bytes);
      if (mounted) setState(() => _estimator = KcalEstimator(items));
    } on FoodVisionException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _measure(int i, Measurement? m) {
    setState(() => _estimator = _estimator!.withMeasurement(i, m));
  }

  String get _title {
    final e = _estimator!;
    final names = e.items.map((i) => i.name).toList();
    return names.length > 3
        ? '${names.take(3).join(', ')} +${names.length - 3}'
        : names.join(', ');
  }

  Future<void> _log() {
    final r = _estimator!.range;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => QuickAddBottomSheet(
        intakeType: MealTypeSuggester.suggestFromTime(DateTime.now()),
        day: DateTime.now(),
        initialTitle: _title,
        initialEnergyKcal: r.median,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Log from a photo')),
      body: ListView(
        key: const Key('food-photo-body'),
        padding: const EdgeInsets.all(Dimens.spacing16),
        children: [
          Text(
            _client.where,
            key: const Key('food-photo-where'),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: Dimens.spacing8),
          Row(
            children: [
              FilledButton.icon(
                key: const Key('food-photo-camera'),
                onPressed: _busy ? null : () => _take(ImageSource.camera),
                icon: const Icon(Icons.photo_camera),
                label: const Text('Camera'),
              ),
              const SizedBox(width: Dimens.spacing8),
              OutlinedButton.icon(
                key: const Key('food-photo-gallery'),
                onPressed: _busy ? null : () => _take(ImageSource.gallery),
                icon: const Icon(Icons.photo_library),
                label: const Text('Gallery'),
              ),
            ],
          ),
          if (_photo != null)
            Padding(
              padding: const EdgeInsets.only(top: Dimens.spacing12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 160,
                  child: Image.memory(
                    _photo!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.all(Dimens.spacing16),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: Dimens.spacing12),
              child: Text(
                _error!,
                key: const Key('food-photo-error'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (_estimator != null) ..._result(theme, _estimator!),
        ],
      ),
    );
  }

  List<Widget> _result(ThemeData theme, KcalEstimator e) {
    final r = e.range;
    final next = e.nextMeasurement;
    final measuredCount = List.generate(
      e.items.length,
      e.isMeasured,
    ).where((m) => m).length;
    return [
      Card(
        key: const Key('food-photo-range-card'),
        margin: const EdgeInsets.only(top: Dimens.spacing12),
        child: Padding(
          padding: const EdgeInsets.all(Dimens.spacing16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${r.median.round()} kcal',
                key: const Key('food-photo-median'),
                style: theme.textTheme.headlineMedium,
              ),
              Text(
                '95% range ${r.low.round()}–${r.high.round()} kcal',
                key: const Key('food-photo-range'),
                style: theme.textTheme.titleMedium,
              ),
              Text(
                measuredCount == 0
                    ? 'From the photo alone. Estimated.'
                    : 'Narrowed by $measuredCount measurement'
                          '${measuredCount == 1 ? '' : 's'}.',
                style: theme.textTheme.bodySmall,
              ),
              if (next != null && !_skipped)
                Padding(
                  padding: const EdgeInsets.only(top: Dimens.spacing8),
                  child: Text(
                    'Next: weigh the ${next.itemName.toLowerCase()}; '
                    'range drops ~${next.dropPercent}%.',
                    key: const Key('food-photo-next'),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
            ],
          ),
        ),
      ),
      if (!_skipped) ...[
        for (var i = 0; i < e.items.length; i++)
          _ItemRow(
            key: Key('food-photo-item-$i'),
            index: i,
            item: e.items[i],
            measured: e.isMeasured(i),
            onMeasure: (m) => _measure(i, m),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('food-photo-skip'),
            onPressed: () => setState(() => _skipped = true),
            child: const Text('Skip measuring'),
          ),
        ),
      ] else
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('food-photo-unskip'),
            onPressed: () => setState(() => _skipped = false),
            child: const Text('Add measurements'),
          ),
        ),
      FilledButton(
        key: const Key('food-photo-log'),
        onPressed: _log,
        child: const Text('Review and log'),
      ),
      Padding(
        padding: const EdgeInsets.only(top: Dimens.spacing8),
        child: Text(
          'Nothing is logged until you confirm on the next sheet.',
          style: theme.textTheme.bodySmall,
        ),
      ),
    ];
  }
}

class _ItemRow extends StatefulWidget {
  final int index;
  final FoodItemEstimate item;
  final bool measured;
  final ValueChanged<Measurement?> onMeasure;

  const _ItemRow({
    super.key,
    required this.index,
    required this.item,
    required this.measured,
    required this.onMeasure,
  });

  @override
  State<_ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends State<_ItemRow> {
  final _controller = TextEditingController();
  MeasurementKind _kind = MeasurementKind.grams;

  static const _labels = {
    MeasurementKind.grams: 'g',
    MeasurementKind.count: 'pieces',
    MeasurementKind.cup: 'cups',
    MeasurementKind.spoon: 'spoons',
    MeasurementKind.plateShare: 'of plate',
  };

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _changed() {
    final v = double.tryParse(_controller.text.trim().replaceAll(',', '.'));
    widget.onMeasure(v == null ? null : Measurement(_kind, v));
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final kinds = [
      for (final k in MeasurementKind.values)
        if (k != MeasurementKind.count || it.gramsPerCount != null) k,
    ];
    return Padding(
      padding: const EdgeInsets.only(top: Dimens.spacing12),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              '${it.name}  (photo guess ~${it.massG.round()} g)',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: Dimens.spacing8),
          Expanded(
            flex: 2,
            child: TextField(
              key: Key('food-photo-measure-${widget.index}'),
              controller: _controller,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: _kind == MeasurementKind.plateShare ? '0.5' : '',
                suffixIcon: widget.measured
                    ? const Icon(Icons.check, size: 18)
                    : null,
              ),
              onChanged: (_) => _changed(),
            ),
          ),
          const SizedBox(width: Dimens.spacing8),
          DropdownButton<MeasurementKind>(
            key: Key('food-photo-unit-${widget.index}'),
            value: _kind,
            items: [
              for (final k in kinds)
                DropdownMenuItem(value: k, child: Text(_labels[k]!)),
            ],
            onChanged: (k) {
              setState(() => _kind = k!);
              _changed();
            },
          ),
        ],
      ),
    );
  }
}
