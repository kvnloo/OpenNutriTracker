import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

const _loaded = HomeLoadedState(
  showDisclaimerDialog: false,
  totalKcalDaily: 2000,
  totalKcalLeft: 1400,
  totalKcalSupplied: 600,
  totalKcalBurned: 0,
  totalCarbsIntake: 70,
  totalFatsIntake: 20,
  totalProteinsIntake: 30,
  totalCarbsGoal: 250,
  totalFatsGoal: 60,
  totalProteinsGoal: 120,
  userActivityList: [],
  breakfastIntakeList: [],
  lunchIntakeList: [],
  dinnerIntakeList: [],
  snackIntakeList: [],
  usesImperialUnits: false,
  bodyWeightUnit: BodyWeightUnit.kg,
  userWeightKg: 70,
  breakfastKcalTarget: 500,
  lunchKcalTarget: 700,
  dinnerKcalTarget: 600,
  snackKcalTarget: 200,
  breakfastSharePct: 25,
  lunchSharePct: 35,
  dinnerSharePct: 30,
  snackSharePct: 10,
  userGender: UserGenderEntity.male,
  userCaloriesProfile: null,
  waterMlToday: 500,
  waterGoalMl: 2000,
  waterIntakes: [],
);

class _FakeHomeBloc extends Fake implements HomeBloc {
  final List<HomeEvent> events = [];
  @override
  HomeState get state => _loaded;
  @override
  Stream<HomeState> get stream => const Stream.empty();
  @override
  bool get isClosed => false;
  @override
  void add(HomeEvent event) => events.add(event);
  @override
  Future<void> close() async {}
}

class _FakeFastingBloc extends Fake implements FastingBloc {
  @override
  FastingState get state => const FastingInitial();
  @override
  Stream<FastingState> get stream => const Stream.empty();
  @override
  bool get isClosed => false;
  @override
  void add(FastingEvent event) {}
  @override
  Future<void> close() async {}
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeImportWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  Future<int> importIfDue() async => 0;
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

void main() {
  final locator = GetIt.instance;
  final boundary = GlobalKey();
  final shotDir = Directory(
    Platform.environment['MEAL_PICKER_SHOTS'] ??
        'build/meal_picker_screenshots',
  );

  setUpAll(() async {
    await _loadFont('Nunito', ['fonts/Nunito.ttf']);
    await _loadFont('Poppins', [
      'fonts/Poppins-Regular.ttf',
      'fonts/Poppins-Medium.ttf',
      'fonts/Poppins-SemiBold.ttf',
    ]);
    await _loadFont('Roboto', [
      '${Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/development/flutter'}'
          '/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/development/flutter'}'
          '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    shotDir.createSync(recursive: true);
  });

  setUp(() {
    locator.registerSingleton<HomeBloc>(_FakeHomeBloc());
    locator.registerFactory<FastingBloc>(_FakeFastingBloc.new);
    locator.registerSingleton<ImportWorkoutsUsecase>(_FakeImportWorkouts());
    locator.registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new);
  });

  tearDown(() => locator.reset());

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2640);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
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
            home: const Scaffold(body: HomePage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The bundled corpus loads through real asset I/O, outside fake time.
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      if (find.byType(ListTile).evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key("meal-picker-card"))),
      alignment: 0.02,
    );
    await tester.pumpAndSettle();
  }

  void setSliders(
    WidgetTester tester, {
    required double lazy,
    required double health,
    required double comfortWeight,
  }) {
    tester
        .widget<Slider>(find.byKey(const Key('meal-picker-slider-laziness')))
        .onChanged!(lazy);
    tester
        .widget<Slider>(find.byKey(const Key('meal-picker-slider-health')))
        .onChanged!(health);
    // The comfort slider's left end is comfort, so it runs mirrored.
    tester
        .widget<Slider>(find.byKey(const Key('meal-picker-slider-comfort')))
        .onChanged!(1 - comfortWeight);
  }

  List<String> shownMealIds(WidgetTester tester) => tester
      .widgetList<ListTile>(
        find.byWidgetPredicate(
          (w) => w is ListTile && w.key.toString().contains('meal-picker-'),
        ),
      )
      .map((t) => (t.key! as ValueKey<String>).value)
      .toList();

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

  final settings = {
    'a_lazy_light': (lazy: 0.9, health: 0.5, comfort: 0.3),
    'b_cook_healthy': (lazy: 0.1, health: 0.95, comfort: 0.2),
    'c_comfort_swap': (lazy: 0.5, health: 0.7, comfort: 0.9),
  };

  testWidgets('home shows three different top-5 lists at three settings', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(find.text('What should I eat?'), findsOneWidget);

    final lists = <String, List<String>>{};
    for (final e in settings.entries) {
      setSliders(
        tester,
        lazy: e.value.lazy,
        health: e.value.health,
        comfortWeight: e.value.comfort,
      );
      await tester.pumpAndSettle();
      final ids = shownMealIds(tester);
      expect(ids, hasLength(5), reason: e.key);
      // Each row: a one-line reason and the effort in minutes.
      expect(find.textContaining(' min'), findsAtLeastNWidgets(5));
      lists[e.key] = ids;
      await shoot(tester, 'home_${e.key}');
    }
    expect(lists.values.map((l) => l.join('|')).toSet(), hasLength(3));
  });

  testWidgets('tapping a meal opens the diary quick-add with its name', (
    tester,
  ) async {
    await pumpHome(tester);
    final first = find
        .byWidgetPredicate(
          (w) => w is ListTile && w.key.toString().contains('meal-picker-'),
        )
        .first;
    final name = ((tester.widget<ListTile>(first).title) as Text).data!;
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(find.byType(QuickAddBottomSheet), findsOneWidget);
    expect(find.text(name), findsWidgets);
  });
}
