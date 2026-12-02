/// One recipe placed on a day of the weekly cooking plan, stored in SQLite.
class MealPlanEntry {
  final int? id;
  final int day;
  final String recipeId;
  final String title;
  final String imageUrl;
  final int calories;
  final bool done;
  final int createdAt;

  const MealPlanEntry({
    this.id,
    required this.day,
    required this.recipeId,
    required this.title,
    this.imageUrl = '',
    this.calories = 0,
    this.done = false,
    this.createdAt = 0,
  });

  /// Day index: 1 = Monday ... 7 = Sunday, matching [DateTime.weekday].
  static const days = [1, 2, 3, 4, 5, 6, 7];

  factory MealPlanEntry.fromMap(Map<String, Object?> m) => MealPlanEntry(
        id: m['id'] as int?,
        day: (m['day'] as int?) ?? 1,
        recipeId: (m['recipe_id'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        imageUrl: (m['image_url'] ?? '').toString(),
        calories: (m['calories'] as int?) ?? 0,
        done: (m['done'] as int?) == 1,
        createdAt: (m['created_at'] as int?) ?? 0,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'day': day,
        'recipe_id': recipeId,
        'title': title,
        'image_url': imageUrl,
        'calories': calories,
        'done': done ? 1 : 0,
        'created_at': createdAt,
      };

  MealPlanEntry copyWith({bool? done}) => MealPlanEntry(
        id: id,
        day: day,
        recipeId: recipeId,
        title: title,
        imageUrl: imageUrl,
        calories: calories,
        done: done ?? this.done,
        createdAt: createdAt,
      );
}
