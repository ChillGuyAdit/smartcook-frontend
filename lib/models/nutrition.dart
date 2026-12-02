/// Nutrition facts of one recipe, read from `GET /api/recipes/:id`.
class RecipeNutrition {
  final String recipeId;
  final String title;
  final String imageUrl;
  final int servings;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final List<String> suitableFor;
  final List<String> notSuitableFor;

  const RecipeNutrition({
    required this.recipeId,
    required this.title,
    this.imageUrl = '',
    this.servings = 1,
    this.calories = 0,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.suitableFor = const [],
    this.notSuitableFor = const [],
  });

  factory RecipeNutrition.fromJson(Map<String, dynamic> json) {
    final n = json['nutrition_info'];
    final info = n is Map ? n : const {};
    final servings = _asDouble(json['servings']).round();
    return RecipeNutrition(
      recipeId: (json['_id'] ?? '').toString(),
      title: (json['title'] ?? 'Resep').toString(),
      imageUrl: (json['image_url'] ?? '').toString(),
      servings: servings < 1 ? 1 : servings,
      calories: _asDouble(info['calories']),
      protein: _asDouble(info['protein']),
      carbs: _asDouble(info['carbs']),
      fat: _asDouble(info['fat']),
      suitableFor: _asStrings(json['suitable_for']),
      notSuitableFor: _asStrings(json['not_suitable_for']),
    );
  }

  /// Energy from each macronutrient: 4 kcal per gram of protein and
  /// carbohydrate, 9 kcal per gram of fat.
  double get proteinKcal => protein * 4;
  double get carbsKcal => carbs * 4;
  double get fatKcal => fat * 9;
  double get macroKcal => proteinKcal + carbsKcal + fatKcal;

  /// Share of macro energy (0..1); 0 when no macro data is present.
  double share(double kcal) => macroKcal <= 0 ? 0 : kcal / macroKcal;

  bool get hasMacros => macroKcal > 0;

  /// Calories as a share of a 2000 kcal daily reference.
  double get dailyShare => calories / 2000;

  static double _asDouble(Object? v) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? 0;
  }

  static List<String> _asStrings(Object? v) => v is List
      ? v.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
      : const [];
}
