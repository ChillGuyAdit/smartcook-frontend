import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/l10n/strings.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme_colors.dart';
import '../core/theme/shadows.dart';
import '../models/meal_plan.dart';
import '../service/local_database.dart';
import 'masakan.dart';

/// Storage used by [MealPlanPage]; tests replace it with an in-memory fake.
abstract class MealPlanStore {
  Future<List<MealPlanEntry>> load();
  Future<void> setDone(int id, bool done);
  Future<void> remove(int id);
}

class SqliteMealPlanStore implements MealPlanStore {
  const SqliteMealPlanStore();
  @override
  Future<List<MealPlanEntry>> load() => LocalDatabase.mealPlans();
  @override
  Future<void> setDone(int id, bool done) =>
      LocalDatabase.setMealPlanDone(id, done);
  @override
  Future<void> remove(int id) => LocalDatabase.deleteMealPlan(id);
}

/// Weekly cooking plan kept in SQLite, so it also works offline.
class MealPlanPage extends StatefulWidget {
  static const routeName = '/meal-plan';
  static const lastDayKey = 'meal_plan_last_day';

  final MealPlanStore store;

  const MealPlanPage({super.key, this.store = const SqliteMealPlanStore()});

  @override
  State<MealPlanPage> createState() => _MealPlanPageState();
}

class _MealPlanPageState extends State<MealPlanPage> {
  late Future<List<MealPlanEntry>> _future;
  int _day = DateTime.now().weekday;

  @override
  void initState() {
    super.initState();
    _future = widget.store.load();
    _restoreDay();
  }

  Future<void> _restoreDay() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getInt(MealPlanPage.lastDayKey);
    if (saved != null && saved >= 1 && saved <= 7 && mounted) {
      setState(() => _day = saved);
    }
  }

  Future<void> _selectDay(int day) async {
    setState(() => _day = day);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(MealPlanPage.lastDayKey, day);
  }

  void _reload() {
    setState(() {
      _future = widget.store.load();
    });
  }

  Future<void> _toggle(MealPlanEntry e, bool done) async {
    await widget.store.setDone(e.id!, done);
    _reload();
  }

  Future<void> _remove(MealPlanEntry e) async {
    final messenger = ScaffoldMessenger.of(context);
    final s = context.s;
    await widget.store.remove(e.id!);
    _reload();
    messenger.showSnackBar(SnackBar(content: Text(s.removedFromPlan)));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        title: Text(s.mealPlan),
        backgroundColor: context.colors.background,
        foregroundColor: context.colors.textPrimary,
        elevation: 0,
      ),
      body: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                for (final d in MealPlanEntry.days)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: ValueKey('day-$d'),
                      label: Text(s.weekDays[d - 1]),
                      selected: _day == d,
                      selectedColor: AppColors.primary,
                      labelStyle: TextStyle(
                        color: _day == d
                            ? Colors.white
                            : context.colors.textPrimary,
                      ),
                      onSelected: (_) => _selectDay(d),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<MealPlanEntry>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(s.mealPlanLoadFailed,
                            style:
                                TextStyle(color: context.colors.textSecondary)),
                        const SizedBox(height: 12),
                        OutlinedButton(
                            onPressed: _reload, child: Text(s.updateRetry)),
                      ],
                    ),
                  );
                }
                final items =
                    snapshot.data!.where((e) => e.day == _day).toList();
                if (items.isEmpty) {
                  return Center(
                    child: Text(
                      s.mealPlanEmpty,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.textSecondary),
                    ),
                  );
                }
                final total = items.fold<int>(0, (a, e) => a + e.calories);
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    Text(
                      '${s.plannedCalories}: $total ${s.kcalUnit}',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: context.colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final e in items) _buildEntry(context, e),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntry(BuildContext context, MealPlanEntry e) {
    final image = e.imageUrl.startsWith('http')
        ? NetworkImage(e.imageUrl) as ImageProvider
        : const AssetImage('image/jagung_bowl.png');
    return Dismissible(
      key: ValueKey('plan-${e.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: AppColors.error,
          borderRadius: BorderRadius.circular(18),
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => _remove(e),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: context.softShadow,
        ),
        child: Material(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            leading: CircleAvatar(radius: 26, backgroundImage: image),
            title: Text(
              e.title,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: context.colors.textPrimary,
                decoration: e.done ? TextDecoration.lineThrough : null,
              ),
            ),
            subtitle: Text('${e.calories} ${context.s.kcalUnit}',
                style: TextStyle(color: context.colors.textSecondary)),
            trailing: Checkbox(
              value: e.done,
              activeColor: AppColors.primary,
              onChanged: (v) => _toggle(e, v ?? false),
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => MasakanPage(recipeId: e.recipeId),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
