import 'package:flutter/material.dart';

import '../core/l10n/strings.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme_colors.dart';
import '../core/theme/shadows.dart';
import '../models/nutrition.dart';
import '../service/recipe_repository.dart';

/// Arguments for the `/nutrition` route.
class NutritionArgs {
  final String recipeId;
  final String title;
  const NutritionArgs({required this.recipeId, this.title = ''});
}

/// Nutrition facts of one recipe, opened from the recipe detail page.
class NutritionPage extends StatefulWidget {
  static const routeName = '/nutrition';

  final NutritionArgs args;
  final Future<RecipeNutrition> Function(String recipeId)? loader;

  const NutritionPage({super.key, required this.args, this.loader});

  @override
  State<NutritionPage> createState() => _NutritionPageState();
}

class _NutritionPageState extends State<NutritionPage> {
  late Future<RecipeNutrition> _future;

  static const _proteinColor = Color(0xFF4C9A2A);
  static const _carbsColor = Color(0xFFF5A623);
  static const _fatColor = Color(0xFFE5533D);

  @override
  void initState() {
    super.initState();
    _future = _fetch();
  }

  Future<RecipeNutrition> _fetch() =>
      (widget.loader ?? RecipeRepository.fetchNutrition)(widget.args.recipeId);

  void _reload() {
    setState(() {
      _future = _fetch();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        title: Text(s.nutritionInfo),
        backgroundColor: context.colors.background,
        foregroundColor: context.colors.textPrimary,
        elevation: 0,
      ),
      body: FutureBuilder<RecipeNutrition>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _ErrorView(message: s.nutritionLoadFailed, onRetry: _reload);
          }
          return _buildContent(context, snapshot.data!);
        },
      ),
    );
  }

  Widget _buildContent(BuildContext context, RecipeNutrition n) {
    final s = context.s;
    final title = n.title.isNotEmpty ? n.title : widget.args.title;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: context.colors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${s.nutritionPerServing} · ${n.servings}x',
          style: TextStyle(color: context.colors.textSecondary),
        ),
        const SizedBox(height: 20),
        _card(
          context,
          child: Row(
            children: [
              const Icon(Icons.local_fire_department_rounded,
                  color: AppColors.primary, size: 40),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${n.calories.round()} ${s.kcalUnit}',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: context.colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: n.dailyShare.clamp(0.0, 1.0),
                        minHeight: 8,
                        color: AppColors.primary,
                        backgroundColor:
                            AppColors.primary.withValues(alpha: 0.15),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${(n.dailyShare * 100).round()}% ${s.dailyNeedShare}',
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _card(
          context,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.macroBreakdown,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: context.colors.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              if (!n.hasMacros)
                Text(s.noMacroData,
                    style: TextStyle(color: context.colors.textSecondary))
              else ...[
                _macroRow(context, s.protein, n.protein, n.share(n.proteinKcal),
                    _proteinColor),
                _macroRow(context, s.carbs, n.carbs, n.share(n.carbsKcal),
                    _carbsColor),
                _macroRow(context, s.fat, n.fat, n.share(n.fatKcal), _fatColor),
              ],
            ],
          ),
        ),
        if (n.suitableFor.isNotEmpty) ...[
          const SizedBox(height: 16),
          _tagCard(context, s.nutriSuitableFor, n.suitableFor, _proteinColor),
        ],
        if (n.notSuitableFor.isNotEmpty) ...[
          const SizedBox(height: 16),
          _tagCard(context, s.nutriNotSuitableFor, n.notSuitableFor, _fatColor),
        ],
      ],
    );
  }

  Widget _card(BuildContext context, {required Widget child}) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: context.softShadow,
        ),
        child: child,
      );

  Widget _macroRow(BuildContext context, String label, double grams,
      double share, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(color: context.colors.textPrimary)),
              ),
              Text(
                '${grams.toStringAsFixed(grams % 1 == 0 ? 0 : 1)} g · ${(share * 100).round()}%',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: context.colors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: share,
              minHeight: 8,
              color: color,
              backgroundColor: color.withValues(alpha: 0.15),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tagCard(
      BuildContext context, String title, List<String> tags, Color color) {
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: context.colors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in tags)
                Chip(
                  label: Text(t),
                  backgroundColor: color.withValues(alpha: 0.12),
                  side: BorderSide.none,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded,
                size: 48, color: context.colors.textSecondary),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textSecondary),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(context.s.updateRetry),
            ),
          ],
        ),
      ),
    );
  }
}
