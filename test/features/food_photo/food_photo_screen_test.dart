import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/food_photo/data/food_vision_client.dart';
import 'package:opennutritracker/features/food_photo/domain/kcal_estimator.dart';
import 'package:opennutritracker/features/food_photo/presentation/food_photo_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import 'kcal_estimator_test.dart' show samplePlate;

class _FakeVision implements FoodVisionClient {
  int calls = 0;
  @override
  String get where =>
      'Gemma 4 E4B (MLX) on your Studio. The photo is not sent to any hosted model.';
  @override
  Future<List<FoodItemEstimate>> analyse(Uint8List jpeg) async {
    calls++;
    return samplePlate;
  }
}

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(
      Future.value(ByteData.sublistView(File(p).readAsBytesSync())),
    );
  }
  await loader.load();
}

(int, int) _parseRange(String text) {
  final m = RegExp(r'range (\d+)–(\d+) kcal').firstMatch(text)!;
  return (int.parse(m.group(1)!), int.parse(m.group(2)!));
}

void main() {
  final boundary = GlobalKey();
  final shotDir = Directory(
    Platform.environment['FOOD_PHOTO_SHOTS'] ?? 'build/food_photo_screenshots',
  );
  final photo = File('test/features/food_photo/sample_plate.jpg');

  setUpAll(() async {
    final root =
        Platform.environment['FLUTTER_ROOT'] ??
        '${Platform.environment['HOME']}/development/flutter';
    await _loadFont('Nunito', ['fonts/Nunito.ttf']);
    await _loadFont('Poppins', [
      'fonts/Poppins-Regular.ttf',
      'fonts/Poppins-Medium.ttf',
      'fonts/Poppins-SemiBold.ttf',
    ]);
    await _loadFont('Roboto', [
      '$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    shotDir.createSync(recursive: true);
  });

  Future<_FakeVision> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final fake = _FakeVision();
    final bytes = photo.existsSync()
        ? photo.readAsBytesSync()
        : Uint8List.fromList([0]);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ChangeNotifierProvider<EnergyUnitProvider>(
          create: (_) => EnergyUnitProvider(),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(AppPalette.light),
            localizationsDelegates: const [
              S.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            supportedLocales: S.supportedLocales,
            home: FoodPhotoScreen(
              client: fake,
              initialPhoto: bytes,
              pickPhoto: (ImageSource _) async => null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return fake;
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File(
        '${shotDir.path}/$name.png',
      ).writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  String rangeText(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('food-photo-range'))).data!;

  testWidgets('one photo: wide range, then a typed 150 g narrows it', (
    tester,
  ) async {
    final fake = await pump(tester);
    expect(fake.calls, 1);
    expect(find.byKey(const Key('food-photo-where')), findsOneWidget);
    expect(find.textContaining('Studio'), findsWidgets);

    final (lowA, highA) = _parseRange(rangeText(tester));
    expect(find.text('From the photo alone. Estimated.'), findsOneWidget);
    expect(
      find.byKey(const Key('food-photo-next')).evaluate().isNotEmpty,
      isTrue,
    );
    final next = tester
        .widget<Text>(find.byKey(const Key('food-photo-next')))
        .data!;
    expect(next, startsWith('Next: weigh the rice; range drops ~'));
    await shoot(tester, 'photo_a_wide');

    await tester.enterText(
      find.byKey(const Key('food-photo-measure-0')),
      '150',
    );
    await tester.pumpAndSettle();
    final (lowB, highB) = _parseRange(rangeText(tester));
    // ignore: avoid_print
    print('photo only: $lowA-$highA kcal   +150 g rice: $lowB-$highB kcal');
    expect(highB - lowB, lessThan(highA - lowA));
    expect(find.text('Narrowed by 1 measurement.'), findsOneWidget);
    // Advice moves on to the next biggest source of spread.
    expect(
      tester.widget<Text>(find.byKey(const Key('food-photo-next'))).data,
      startsWith('Next: weigh the chicken'),
    );
    await shoot(tester, 'photo_b_150g_rice');
  });

  testWidgets(
    'measuring is optional: one tap skips it and logging still works',
    (tester) async {
      await pump(tester);
      final before = rangeText(tester);
      await tester.tap(find.byKey(const Key('food-photo-skip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('food-photo-measure-0')), findsNothing);
      expect(find.byKey(const Key('food-photo-next')), findsNothing);
      expect(rangeText(tester), before);
      expect(find.byKey(const Key('food-photo-log')), findsOneWidget);
    },
  );

  testWidgets('log opens the confirm sheet prefilled; nothing is auto-logged', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(
      find.byKey(const Key('food-photo-measure-0')),
      '150',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('food-photo-log')));
    await tester.tap(find.byKey(const Key('food-photo-log')));
    await tester.pumpAndSettle();
    expect(find.byType(QuickAddBottomSheet), findsOneWidget);
    expect(find.text('Rice, Chicken, Broccoli'), findsOneWidget);
    final energy = tester
        .widgetList<TextField>(find.byType(TextField))
        .map((f) => f.controller?.text ?? '')
        .where((t) => int.tryParse(t) != null && int.parse(t) > 100)
        .toList();
    expect(energy, isNotEmpty);
    await shoot(tester, 'photo_c_confirm_sheet');
    // The sheet is open and unconfirmed: the screen never saved anything.
    expect(find.byType(QuickAddBottomSheet), findsOneWidget);
  });
}
