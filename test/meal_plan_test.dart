import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartcook/core/theme/app_theme.dart';
import 'package:smartcook/core/theme/language_controller.dart';
import 'package:smartcook/models/meal_plan.dart';
import 'package:smartcook/page/meal_plan_page.dart';
import 'package:smartcook/service/local_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeStore implements MealPlanStore {
  final List<MealPlanEntry> items;
  _FakeStore(this.items);
  @override
  Future<List<MealPlanEntry>> load() async => List.of(items);
  @override
  Future<void> setDone(int id, bool done) async {
    final i = items.indexWhere((e) => e.id == id);
    items[i] = items[i].copyWith(done: done);
  }

  @override
  Future<void> remove(int id) async => items.removeWhere((e) => e.id == id);
}

Widget _app(MealPlanStore store) => MaterialApp(
      theme: AppTheme.light,
      locale: const Locale('id'),
      supportedLocales: LanguageController.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: MealPlanPage(store: store),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUp(() async {
    SharedPreferences.setMockInitialValues({MealPlanPage.lastDayKey: 1});
    await LocalDatabase.close();
    LocalDatabase.pathOverride = inMemoryDatabasePath;
  });

  tearDown(LocalDatabase.close);

  group('SQLite meal_plans', () {
    test('tambah, baca urut hari, tolak duplikat', () async {
      expect(
          await LocalDatabase.addMealPlan(const MealPlanEntry(
              day: 3, recipeId: 'b', title: 'Soto', calories: 300)),
          isTrue);
      await LocalDatabase.addMealPlan(const MealPlanEntry(
          day: 1, recipeId: 'a', title: 'Nasi Goreng', calories: 500));
      expect(
          await LocalDatabase.addMealPlan(
              const MealPlanEntry(day: 3, recipeId: 'b', title: 'Soto')),
          isFalse);
      final all = await LocalDatabase.mealPlans();
      expect(all.map((e) => e.title), ['Nasi Goreng', 'Soto']);
      expect(all.last.calories, 300);
    });

    test('tandai selesai lalu hapus', () async {
      await LocalDatabase.addMealPlan(
          const MealPlanEntry(day: 2, recipeId: 'a', title: 'Pecel'));
      final id = (await LocalDatabase.mealPlans()).single.id!;
      await LocalDatabase.setMealPlanDone(id, true);
      expect((await LocalDatabase.mealPlans()).single.done, isTrue);
      await LocalDatabase.deleteMealPlan(id);
      expect(await LocalDatabase.mealPlans(), isEmpty);
    });

    test('clearAll ikut mengosongkan rencana', () async {
      await LocalDatabase.addMealPlan(
          const MealPlanEntry(day: 2, recipeId: 'a', title: 'Pecel'));
      await LocalDatabase.clearAll();
      expect(await LocalDatabase.mealPlans(), isEmpty);
    });
  });

  testWidgets('menampilkan resep hari terpilih dan total kalori',
      (tester) async {
    final store = _FakeStore([
      const MealPlanEntry(
          id: 1, day: 1, recipeId: 'a', title: 'Nasi Goreng', calories: 500),
      const MealPlanEntry(
          id: 2, day: 1, recipeId: 'b', title: 'Es Teh', calories: 90),
      const MealPlanEntry(
          id: 3, day: 2, recipeId: 'c', title: 'Soto', calories: 300),
    ]);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();
    expect(find.text('Nasi Goreng'), findsOneWidget);
    expect(find.text('Soto'), findsNothing);
    expect(find.text('Total kalori hari terpilih: 590 kkal'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('day-2')));
    await tester.pumpAndSettle();
    expect(find.text('Soto'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(MealPlanPage.lastDayKey), 2);
  });

  testWidgets('checkbox menandai selesai, hari kosong tampil pesan',
      (tester) async {
    final store = _FakeStore([
      const MealPlanEntry(id: 1, day: 1, recipeId: 'a', title: 'Nasi Goreng'),
    ]);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(store.items.single.done, isTrue);

    await tester.tap(find.byKey(const ValueKey('day-5')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Belum ada rencana'), findsOneWidget);
  });
}
