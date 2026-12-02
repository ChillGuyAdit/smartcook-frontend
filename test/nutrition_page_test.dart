import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartcook/core/theme/app_theme.dart';
import 'package:smartcook/core/theme/language_controller.dart';
import 'package:smartcook/models/nutrition.dart';
import 'package:smartcook/page/nutrition_page.dart';
import 'package:smartcook/service/recipe_repository.dart';

Widget _app(Future<RecipeNutrition> Function(String) loader) => MaterialApp(
      theme: AppTheme.light,
      locale: const Locale('id'),
      supportedLocales: LanguageController.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: NutritionPage(
        args: const NutritionArgs(recipeId: 'r1', title: 'Sop Ayam'),
        loader: loader,
      ),
    );

void main() {
  group('RecipeNutrition.fromJson', () {
    test('membaca nutrition_info dan menghitung energi makro', () {
      final n = RecipeNutrition.fromJson({
        '_id': 'r1',
        'title': 'Sop Ayam',
        'servings': 2,
        'nutrition_info': {
          'calories': 400,
          'protein': 25,
          'carbs': 50,
          'fat': 10
        },
        'suitable_for': ['diet'],
      });
      expect(n.calories, 400);
      expect(n.proteinKcal, 100);
      expect(n.carbsKcal, 200);
      expect(n.fatKcal, 90);
      expect(n.share(n.carbsKcal), closeTo(200 / 390, 1e-9));
      expect(n.dailyShare, 0.2);
      expect(n.suitableFor, ['diet']);
    });

    test('field kosong atau string tetap aman', () {
      final n = RecipeNutrition.fromJson({
        '_id': 'x',
        'nutrition_info': {'calories': '120', 'protein': null},
      });
      expect(n.calories, 120);
      expect(n.hasMacros, isFalse);
      expect(n.share(0), 0);
      expect(n.servings, 1);
    });

    test('parseNutrition menolak format yang salah', () {
      expect(() => RecipeRepository.parseNutrition([1, 2]),
          throwsA(isA<RecipeLoadException>()));
      expect(RecipeRepository.parseNutrition({'_id': 'a', 'title': 'B'}).title,
          'B');
    });
  });

  testWidgets('loading: indikator tampil selama menunggu', (tester) async {
    final c = Completer<RecipeNutrition>();
    await tester.pumpWidget(_app((_) => c.future));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    c.complete(const RecipeNutrition(recipeId: 'r1', title: 'Sop Ayam'));
    await tester.pumpAndSettle();
  });

  testWidgets('success: kalori dan makro tampil', (tester) async {
    await tester.pumpWidget(_app((id) async => RecipeNutrition(
          recipeId: id,
          title: 'Sop Ayam',
          calories: 400,
          protein: 25,
          carbs: 50,
          fat: 10,
        )));
    await tester.pumpAndSettle();
    expect(find.text('400 kkal'), findsOneWidget);
    expect(find.text('Protein'), findsOneWidget);
    expect(find.text('20% dari kebutuhan harian 2000 kkal'), findsOneWidget);
  });

  testWidgets('error: pesan galat lalu coba lagi berhasil', (tester) async {
    var calls = 0;
    await tester.pumpWidget(_app((id) async {
      calls++;
      if (calls == 1) throw const RecipeLoadException('mati');
      return RecipeNutrition(recipeId: id, title: 'Sop Ayam', calories: 100);
    }));
    await tester.pumpAndSettle();
    expect(find.textContaining('Info gizi belum bisa dimuat'), findsOneWidget);
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(find.text('100 kkal'), findsOneWidget);
    expect(calls, 2);
  });
}
