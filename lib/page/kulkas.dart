import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:smartcook/service/api_service.dart';

import '../controllers/fridge_controller.dart';
import '../models/fridge_item.dart';
import '../service/fridge_repository.dart';
import '../service/photo_service.dart';
import '../core/theme/app_theme_colors.dart';
import '../core/theme/shadows.dart';
import 'reusable/fridge_details_fields.dart';
import 'tambahkan_bahan.dart';
import '../core/l10n/strings.dart';

class KulkasPage extends StatefulWidget {
  const KulkasPage({super.key, this.loader});

  /// Test seam: where the fridge list comes from. Defaults to the API.
  final Future<ApiResponse> Function()? loader;

  @override
  State<KulkasPage> createState() => _KulkasPageState();
}

class _KulkasPageState extends State<KulkasPage> {
  /// All list state lives in the GetX controller; widgets read it inside Obx.
  late final FridgeController _c;
  late final String _tag = 'fridge-${identityHashCode(this)}';
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _qtyController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  final List<Color> _themeColors = [
    const Color(0xFF4CAF50),
    const Color(0xFF1B5E20),
  ];

  @override
  void initState() {
    super.initState();
    _c = Get.put(
        FridgeController(
          repository: FridgeRepository(loader: widget.loader),
          onError: _showDeleteError,
        ),
        tag: _tag);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _qtyController.dispose();
    _searchController.dispose();
    // onClose() commits deletes that were still waiting for Undo.
    Get.delete<FridgeController>(tag: _tag);
    super.dispose();
  }

  void _showDeleteError(String? message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(message ?? context.s.deleteFailed),
    ));
  }

  /// "2" instead of "2.0"; "0.5" stays "0.5".
  static String _qtyText(num n) =>
      n == n.roundToDouble() ? n.round().toString() : n.toString();

  /// Chip text for an expiry-filter option. The option string itself is the
  /// logic key (compared in the filter), so only its label is translated.
  String _filterLabel(String opt) => switch (opt) {
        'Semua' => context.s.allLabel,
        'Kadaluarsa' => context.s.expiredLabel,
        '< 3 Hari' => context.s.lessThanDays(3),
        '< 7 Hari' => context.s.lessThanDays(7),
        _ => opt,
      };

  // Teks Tanggal Kadaluarsa
  String _getExpiredText(int? diffDays) {
    if (diffDays == null) return context.s.noExpiryDate;
    if (diffDays < 0) return context.s.expiredLabel;
    if (diffDays == 0) return context.s.todayLabel;
    if (diffDays == 1) return context.s.tomorrowLabel;
    return context.s.daysLeft(diffDays);
  }

  // Warna Teks Kadaluarsa
  Color _getExpiredColor(int? diffDays) {
    if (diffDays == null) return context.colors.textSecondary;
    if (diffDays < 0) return Colors.red;
    if (diffDays <= 3)
      return Colors.orange.shade800; // Peringatan jika < 3 hari
    return Colors.green;
  }

  void _showSuccessPopup(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
      content: Row(
        children: [
          const Icon(Icons.check_circle_rounded, color: Color(0xFF81C784)),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ],
      ),
    ));
  }

  void _showDeleteConfirmation(String? id, String itemName) {
    showDialog(
      context: context,
      builder: (context) {
        return Dialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          elevation: 0,
          backgroundColor: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(20),
              boxShadow: context.floatShadow,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.red.withValues(alpha: 0.18)
                        : Colors.red.shade50,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.warning_rounded,
                      color: Colors.redAccent, size: 40),
                ),
                const SizedBox(height: 15),
                Text(
                  context.s.deleteIngredientTitle,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: context.colors.textPrimary),
                ),
                const SizedBox(height: 10),
                Text(
                  context.s.deleteIngredientBody(itemName),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: context.colors.textSecondary, fontSize: 14),
                ),
                const SizedBox(height: 25),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        context.s.cancel,
                        style: TextStyle(
                            color: context.colors.textSecondary,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        elevation: 0,
                      ),
                      onPressed: () {
                        Navigator.pop(context);
                        _deleteItem(id);
                      },
                      child: Text(
                        context.s.yesDelete,
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Fungsi untuk memunculkan Pop Up Filter (Diperbarui dengan Filter Expired)
  void _showFilterMenu(BuildContext context) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: context.s.filterDismiss,
      pageBuilder: (context, anim1, anim2) {
        return Align(
          alignment: Alignment.topRight,
          child: Container(
            margin: const EdgeInsets.only(top: 150, right: 20),
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: 280, // Sedikit dilebarkan agar chip filter muat
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: context.floatShadow,
                ),
                child: StatefulBuilder(
                  builder: (context, setPopupState) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.s.sortAndFilter,
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: context.colors.textPrimary)),
                        const Divider(),

                        // --- SORTING STOK ---
                        Text(context.s.sortBy,
                            style: TextStyle(
                                fontSize: 12,
                                color: context.colors.textSecondary)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setPopupState(
                                    () => _c.sortOption.value = "Terbanyak"),
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  decoration: BoxDecoration(
                                    color: _c.sortOption.value == "Terbanyak"
                                        ? _themeColors[0]
                                        : context.colors.surfaceVariant,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    context.s.mostStock,
                                    style: TextStyle(
                                      color: _c.sortOption.value == "Terbanyak"
                                          ? Colors.white
                                          : context.colors.textSecondary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setPopupState(
                                    () => _c.sortOption.value = "Terdikit"),
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  decoration: BoxDecoration(
                                    color: _c.sortOption.value == "Terdikit"
                                        ? _themeColors[0]
                                        : context.colors.surfaceVariant,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    context.s.leastStock,
                                    style: TextStyle(
                                      color: _c.sortOption.value == "Terdikit"
                                          ? Colors.white
                                          : context.colors.textSecondary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setPopupState(
                                    () => _c.sortOption.value = "Kadaluarsa"),
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  decoration: BoxDecoration(
                                    color: _c.sortOption.value == "Kadaluarsa"
                                        ? _themeColors[0]
                                        : context.colors.surfaceVariant,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    context.s.soonestExpiry,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: _c.sortOption.value == "Kadaluarsa"
                                          ? Colors.white
                                          : context.colors.textSecondary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // --- FILTER KADALUARSA (BARU) ---
                        Text(context.s.expiryFilter,
                            style: TextStyle(
                                fontSize: 12,
                                color: context.colors.textSecondary)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            "Semua",
                            "Kadaluarsa",
                            "< 3 Hari",
                            "< 7 Hari"
                          ].map((opt) {
                            final isSelected = _c.expiredFilter.value == opt;
                            return ChoiceChip(
                              label: Text(_filterLabel(opt),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isSelected
                                        ? Colors.white
                                        : context.colors.textPrimary,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  )),
                              selected: isSelected,
                              selectedColor: _themeColors[0],
                              backgroundColor: context.colors.surfaceVariant,
                              showCheckmark: false,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                              onSelected: (val) {
                                setPopupState(
                                    () => _c.expiredFilter.value = opt);
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),

                        // --- FILTER MAKSIMAL STOK ---
                        Text(context.s.maxStockLabel,
                            style: TextStyle(
                                fontSize: 12,
                                color: context.colors.textSecondary)),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline,
                                  color: Colors.redAccent),
                              onPressed: () => setPopupState(() => _c
                                  .maxStock.value = _c.maxStock.value >=
                                      FridgeController.noLimit
                                  ? 1000
                                  : (_c.maxStock.value - 10).clamp(5, 1000)),
                            ),
                            Text(
                                _c.maxStock.value >= FridgeController.noLimit
                                    ? "∞"
                                    : "${_c.maxStock.value}",
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                    color: context.colors.textPrimary)),
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline,
                                  color: Colors.green),
                              onPressed: () => setPopupState(() =>
                                  _c.maxStock.value = _c.maxStock.value >=
                                              FridgeController.noLimit ||
                                          _c.maxStock.value + 10 > 1000
                                      ? FridgeController.noLimit
                                      : _c.maxStock.value + 10),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // TOMBOL TERAPKAN
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1E1E1E),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                            onPressed: () {
                              Navigator.pop(context);
                            },
                            child: Text(context.s.apply,
                                style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold)),
                          ),
                        )
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // Bottom Modal Sheet HANYA untuk Edit
  void _showEditForm(String id) {
    final item = _c.items.firstWhereOrNull((e) => e.id == id);
    if (item == null) return;
    _nameController.text = item.name;
    _qtyController.text = _qtyText(item.quantity);
    String unit = item.unit ?? 'pcs';
    bool saving = false;
    DateTime? expiry = item.expiredDate;

    showModalBottomSheet(
      context: context,
      elevation: 5,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: context.colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      builder: (_) => StatefulBuilder(builder: (sheetContext, setSheet) {
        return SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.only(
              top: 4,
              left: 20,
              right: 20,
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 25,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.s.editFridgeIngredient,
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: context.colors.textPrimary),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _nameController,
                  // The name is the identity of the item (the server cannot rename
                  // it), so it is shown but not editable.
                  enabled: false,
                  style: TextStyle(color: context.colors.textPrimary),
                  decoration: InputDecoration(
                    labelText: context.s.ingredientName,
                    labelStyle: TextStyle(color: context.colors.textSecondary),
                    prefixIcon: const Icon(Icons.restaurant_menu,
                        color: Color(0xFF4CAF50)),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide:
                          const BorderSide(color: Color(0xFF4CAF50), width: 2),
                    ),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 15),
                TextField(
                  controller: _qtyController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: TextStyle(color: context.colors.textPrimary),
                  decoration: InputDecoration(
                    labelText: context.s.quantity,
                    labelStyle: TextStyle(color: context.colors.textSecondary),
                    prefixIcon: const Icon(Icons.format_list_numbered,
                        color: Color(0xFF4CAF50)),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide:
                          const BorderSide(color: Color(0xFF4CAF50), width: 2),
                    ),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 18),
                FridgeDetailsFields(
                  unit: unit,
                  expiry: expiry,
                  onUnit: (u) => setSheet(() => unit = u),
                  onExpiry: (d) => setSheet(() => expiry = d),
                ),
                const SizedBox(height: 25),
                ElevatedButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final typed = num.tryParse(
                              _qtyController.text.trim().replaceAll(',', '.'));
                          if (typed == null || typed < 0 || typed > 1000000) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  behavior: SnackBarBehavior.floating,
                                  content: Text(context.s.invalidQuantity)),
                            );
                            return;
                          }
                          setSheet(() => saving = true);
                          final sheetNav = Navigator.of(sheetContext);
                          final error =
                              await _c.updateItem(id, typed, unit, expiry);
                          if (!mounted) return;
                          if (error == null) {
                            sheetNav.pop();
                            _showSuccessPopup(currentStrings.ingredientUpdated);
                          } else {
                            setSheet(() => saving = false);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  behavior: SnackBarBehavior.floating,
                                  content: Text(error.isEmpty
                                      ? context.s.updateFailed
                                      : error)),
                            );
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E1E1E),
                    minimumSize: const Size.fromHeight(55),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: saving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.4, color: Colors.white),
                        )
                      : Text(
                          context.s.saveChanges,
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.white),
                        ),
                )
              ],
            ),
          ),
        );
      }),
    );
  }

  void _deleteItem(String? id) {
    if (id == null) return;
    final name = _c.items.firstWhereOrNull((e) => e.id == id)?.name ?? '';
    if (!_c.scheduleDelete(id)) return;
    HapticFeedback.mediumImpact();

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 4),
      persist: false, // tombol aksi tidak boleh membuatnya menetap
      content: Text(name.isEmpty
          ? currentStrings.ingredientDeleted
          : '${currentStrings.ingredientDeleted}: $name'),
      action: SnackBarAction(
        label: currentStrings.undo,
        onPressed: () => _c.undoDelete(id),
      ),
    ));
  }

  Future<void> _openAddPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const TambahkanBahanPage()),
    );
    if (mounted) _c.load(silent: _c.items.isNotEmpty);
  }

  Widget _buildSummary() {
    final (expired, soon) = _c.expiryCounts;
    if (expired == 0 && soon == 0) return const SizedBox.shrink();
    final target = expired > 0 ? 'Kadaluarsa' : '< 3 Hari';
    final active = _c.expiredFilter.value == target;
    final color = expired > 0 ? Colors.red : Colors.orange.shade800;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Material(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            _c.expiredFilter.value = active ? 'Semua' : target;
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: color, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    context.s.expiringSummary(expired, soon),
                    style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w600,
                        fontSize: 13),
                  ),
                ),
                Icon(
                    active
                        ? Icons.filter_alt_off_rounded
                        : Icons.filter_alt_rounded,
                    color: color,
                    size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyFridge() {
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: Column(
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: _themeColors[0].withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child:
                Icon(Icons.kitchen_rounded, size: 44, color: _themeColors[0]),
          ),
          const SizedBox(height: 16),
          Text(context.s.fridgeEmptyTitle,
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: context.colors.textPrimary)),
          const SizedBox(height: 6),
          Text(context.s.fridgeEmptyBody,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textSecondary)),
          const SizedBox(height: 18),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _themeColors[0],
              minimumSize: const Size(180, 48),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _openAddPage,
            icon: const Icon(Icons.add_rounded),
            label: Text(context.s.addIngredientCta),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeAreaTop = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: context.colors.background,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddPage,
        backgroundColor: _themeColors[0],
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text(context.s.addIngredientCta),
      ),
      body: RefreshIndicator(
        onRefresh: () => _c.load(silent: true),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // --- CUSTOM HEADER ANIMATION (DIUBAH DARI SLIVERAPPBAR) ---
            SliverPersistentHeader(
              pinned: true,
              delegate: _KulkasHeaderDelegate.measured(
                context: context,
                safeArea: safeAreaTop,
                themeColors: _themeColors,
                title: context.s.yourFridge,
                intro: context.s.fridgeIntro,
              ),
            ),

            // --- SEARCH & FILTER BAR ---
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: context.colors.surface,
                          borderRadius: BorderRadius.circular(15),
                          boxShadow: context.softShadow,
                          border: Border.all(color: context.colors.border),
                        ),
                        child: Obx(() => TextField(
                              controller: _searchController,
                              textInputAction: TextInputAction.search,
                              onChanged: (value) =>
                                  _c.searchQuery.value = value,
                              style:
                                  TextStyle(color: context.colors.textPrimary),
                              decoration: InputDecoration(
                                hintText: context.s.searchFridge,
                                hintStyle: TextStyle(
                                    color: context.colors.textDisabled,
                                    fontSize: 14),
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                icon:
                                    Icon(Icons.search, color: _themeColors[0]),
                                suffixIcon: _c.searchQuery.value.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: context.s.clearSearch,
                                        icon: Icon(Icons.close_rounded,
                                            size: 18,
                                            color:
                                                context.colors.textSecondary),
                                        onPressed: () {
                                          _searchController.clear();
                                          _c.searchQuery.value = '';
                                        },
                                      ),
                              ),
                            )),
                      ),
                    ),
                    const SizedBox(width: 12),
                    GestureDetector(
                      onTap: () => _showFilterMenu(context),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: _themeColors[1],
                          borderRadius: BorderRadius.circular(15),
                          boxShadow: [
                            BoxShadow(
                              color: _themeColors[1].withValues(alpha: 0.3),
                              blurRadius: 8,
                              offset: const Offset(0, 4),
                            )
                          ],
                        ),
                        child:
                            const Icon(Icons.tune_rounded, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            SliverToBoxAdapter(child: Obx(_buildSummary)),

            // --- LIST BAHAN KULKAS ---
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
              sliver: Obx(() {
                final visible = _c.visibleItems;
                return _c.isLoading.value
                    ? const SliverToBoxAdapter(
                        child: Center(
                          child: Padding(
                            padding: EdgeInsets.only(top: 50),
                            child: CircularProgressIndicator(),
                          ),
                        ),
                      )
                    : _c.loadFailed.value && _c.items.isEmpty
                        ? SliverToBoxAdapter(
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 50),
                                child: Column(
                                  children: [
                                    Text(
                                      context.s.fridgeLoadFailed,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          color: context.colors.textSecondary,
                                          fontSize: 16),
                                    ),
                                    const SizedBox(height: 12),
                                    TextButton(
                                      onPressed: _c.load,
                                      child: Text(context.s.updateRetry),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : _c.items.isEmpty
                            ? SliverToBoxAdapter(child: _buildEmptyFridge())
                            : visible.isEmpty
                                ? SliverToBoxAdapter(
                                    child: Center(
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 50),
                                        child: Text(
                                          context.s.ingredientsNotFound,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                              color:
                                                  context.colors.textSecondary,
                                              fontSize: 16),
                                        ),
                                      ),
                                    ),
                                  )
                                : SliverList(
                                    delegate: SliverChildBuilderDelegate(
                                      (context, index) {
                                        final item = visible[index];
                                        return Dismissible(
                                          key: ValueKey('fridge-${item.id}'),
                                          direction:
                                              DismissDirection.endToStart,
                                          background: Container(
                                            margin: const EdgeInsets.only(
                                                bottom: 16),
                                            padding: const EdgeInsets.only(
                                                right: 24),
                                            alignment: Alignment.centerRight,
                                            decoration: BoxDecoration(
                                              color: Colors.redAccent,
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            child: const Icon(
                                                Icons.delete_outline_rounded,
                                                color: Colors.white),
                                          ),
                                          onDismissed: (_) =>
                                              _deleteItem(item.id),
                                          child: _buildFridgeListItem(item),
                                        );
                                      },
                                      childCount: visible.length,
                                    ),
                                  );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhotoBox(FridgeItem item, bool isExpired, Color expiredIconBg) {
    final id = item.id;
    final path = id == null ? null : _c.photoPaths[id];
    final busy = id != null && _c.busyPhotoIds.contains(id);
    final iconColor = isExpired ? Colors.red : _themeColors[1];
    return Semantics(
      button: true,
      label: context.s.photoTitle,
      child: InkWell(
        key: ValueKey('photo-${item.id}'),
        borderRadius: BorderRadius.circular(15),
        onTap: id == null || busy ? null : () => _showPhotoSheet(item),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              height: 60,
              width: 60,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: isExpired
                    ? expiredIconBg
                    : _themeColors[0].withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(15),
              ),
              child: busy
                  ? const Center(
                      child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2.5)))
                  : path == null
                      ? Icon(Icons.kitchen_rounded, color: iconColor, size: 30)
                      : Image.file(File(path),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Icon(
                              Icons.kitchen_rounded,
                              color: iconColor,
                              size: 30)),
            ),
            Positioned(
              right: -4,
              bottom: -4,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: _themeColors[1],
                  shape: BoxShape.circle,
                  border: Border.all(color: context.colors.surface, width: 1.5),
                ),
                child: const Icon(Icons.photo_camera_rounded,
                    size: 11, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPhotoSheet(FridgeItem item) async {
    final id = item.id;
    if (id == null) return;
    final s = context.s;
    final last = await _c.photos.lastSource();
    if (!mounted) return;
    final hasPhoto = _c.photoPaths.containsKey(id);
    final tiles = <PhotoSource, Widget>{
      PhotoSource.camera: ListTile(
        key: const ValueKey('photo-camera'),
        leading: const Icon(Icons.photo_camera_rounded),
        title: Text(s.takePhoto),
        onTap: () => Navigator.pop(context, PhotoSource.camera),
      ),
      PhotoSource.gallery: ListTile(
        key: const ValueKey('photo-gallery'),
        leading: const Icon(Icons.photo_library_rounded),
        title: Text(s.pickFromGallery),
        onTap: () => Navigator.pop(context, PhotoSource.gallery),
      ),
    };
    final order = last == PhotoSource.camera
        ? [PhotoSource.camera, PhotoSource.gallery]
        : [PhotoSource.gallery, PhotoSource.camera];
    final picked = await showModalBottomSheet<Object>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('${s.photoTitle}: ${item.name}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            for (final o in order) tiles[o]!,
            if (hasPhoto)
              ListTile(
                key: const ValueKey('photo-remove'),
                leading: const Icon(Icons.delete_outline_rounded,
                    color: Colors.redAccent),
                title: Text(s.removePhoto),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (picked == 'remove') {
      await _c.removePhoto(id);
      messenger.showSnackBar(SnackBar(content: Text(s.photoRemoved)));
      return;
    }
    final result = await _c.attachPhoto(id, picked as PhotoSource);
    if (!mounted) return;
    final msg = switch (result) {
      PhotoSaved() => s.photoSaved,
      PhotoCancelled() => null,
      PhotoDenied(source: PhotoSource.camera) => s.photoDeniedCamera,
      PhotoDenied() => s.photoDeniedGallery,
      PhotoUnavailable() => s.photoNoCamera,
      PhotoFailed() => s.photoFailed,
    };
    if (msg != null) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  // Desain Card List
  Widget _buildFridgeListItem(FridgeItem item) {
    // Hitung status kadaluarsa
    final diffDays = item.daysLeft();
    final isExpired = diffDays != null && diffDays < 0;
    // The expired tint must work on both themes: the old light pink card made
    // the (light) name text invisible in dark mode.
    final dark = Theme.of(context).brightness == Brightness.dark;
    final expiredBg =
        dark ? Colors.red.withValues(alpha: 0.14) : Colors.red.shade50;
    final expiredBorder =
        dark ? Colors.red.withValues(alpha: 0.45) : Colors.red.shade100;
    final expiredIconBg =
        dark ? Colors.red.withValues(alpha: 0.22) : Colors.red.shade100;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isExpired
            ? expiredBg
            : context.colors.surface, // Berubah merah jika expired
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: isExpired ? expiredBorder : context.colors.border),
        boxShadow: context.softShadow,
      ),
      child: Row(
        children: [
          // Foto bahan (atau ikon bila belum ada). Ketuk untuk kamera/galeri.
          Obx(() => _buildPhotoBox(item, isExpired, expiredIconBg)),
          const SizedBox(width: 16),
          // Info Bahan Tengah
          // Info Bahan Tengah
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Nama Bahan
                Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: context.colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),

                // 1. Info Stok (Baris Pertama)
                Row(
                  children: [
                    const Icon(Icons.inventory_2_outlined,
                        size: 14, color: Colors.blueGrey),
                    const SizedBox(width: 4),
                    Flexible(
                        child: Text(
                      context.s.stockLabel(
                          '${_qtyText(item.quantity)}${(item.unit ?? '').isEmpty ? '' : ' ${item.unit}'}'),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.colors.textSecondary,
                      ),
                    )),
                  ],
                ),

                // Jarak vertikal antara Stok dan Kadaluarsa
                const SizedBox(height: 4),

                // 2. Info Kadaluarsa (Baris Kedua)
                Row(
                  children: [
                    Icon(Icons.event_busy_rounded,
                        size: 14, color: _getExpiredColor(diffDays)),
                    const SizedBox(width: 4),
                    Flexible(
                        child: Text(
                      _getExpiredText(diffDays),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _getExpiredColor(diffDays),
                      ),
                    )),
                  ],
                ),
              ],
            ),
          ),
          // Tombol Aksi Kanan (Edit & Delete)
          IconButton(
            tooltip: context.s.editFridgeIngredient,
            onPressed: () => _showEditForm(item.id!),
            icon: Icon(Icons.edit_note_rounded,
                color: context.colors.textPrimary),
            style: IconButton.styleFrom(
              side: BorderSide(color: context.colors.border),
            ),
          ),
          IconButton(
            tooltip: context.s.delete,
            onPressed: () => _showDeleteConfirmation(item.id, item.name),
            icon: const Icon(Icons.delete_outline_rounded,
                color: Colors.redAccent),
            style: IconButton.styleFrom(
              backgroundColor: dark
                  ? Colors.red.withValues(alpha: 0.18)
                  : Colors.red.shade50,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// DELEGATE CUSTOM HEADER UNTUK ANIMASI SCROLL PINDAH KE KANAN TOMBOL BACK
// ============================================================================
class _KulkasHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double safeArea;
  final List<Color> themeColors;
  final String title;
  final String intro;
  final double _min;
  final double _max;
  // Height of the title + intro block in the expanded state.
  final double _blockHeight;

  static const double _backTop = 12; // gap above the back button
  static const double _backSize = 36; // 8 padding + 20 icon + 8 padding
  static const double _gap = 10; // back button -> title
  static const double _bottom = 16; // under the intro

  _KulkasHeaderDelegate._({
    required this.safeArea,
    required this.themeColors,
    required this.title,
    required this.intro,
    required double min,
    required double max,
    required double blockHeight,
  })  : _min = min,
        _max = max,
        _blockHeight = blockHeight;

  /// Sizes the header from its text. Fixed numbers (170dp, "title at +46")
  /// broke on phones with a tall status bar, a bigger system font or a longer
  /// translation: the title sat on the back button and the intro ran into the
  /// search bar.
  factory _KulkasHeaderDelegate.measured({
    required BuildContext context,
    required double safeArea,
    required List<Color> themeColors,
    required String title,
    required String intro,
  }) {
    final media = MediaQuery.of(context);
    // Measure with the same inherited style the Text widgets will use,
    // otherwise a theme font/height makes the real text taller than measured.
    final base = DefaultTextStyle.of(context).style;
    final width = (media.size.width - 32).clamp(80.0, 4000.0);
    double height(String text, TextStyle style, int lines, double w) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        maxLines: lines,
        textDirection: TextDirection.ltr,
        textScaler: media.textScaler,
      )..layout(maxWidth: w);
      return painter.height;
    }

    const titleStyle = TextStyle(fontSize: 24, fontWeight: FontWeight.bold);
    const introStyle = TextStyle(fontSize: 12, height: 1.2);
    final titleH = height(title, titleStyle, 2, width);
    final introH = height(intro, introStyle, 2, width);
    final block = titleH + 6 + introH;
    final expanded = safeArea + _backTop + _backSize + _gap + block + _bottom;

    // Collapsed: the block sits to the right of the back button.
    final colW = (media.size.width - 60 - 16).clamp(80.0, 4000.0);
    final colBlock = height(
            title,
            const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            2,
            colW) +
        2 +
        height(intro, const TextStyle(fontSize: 10, height: 1.2), 2, colW);
    final collapsed = safeArea + 10 + colBlock + 10;

    final min = collapsed < safeArea + 70 ? safeArea + 70 : collapsed;
    final max = expanded < 170 ? 170.0 : expanded;
    return _KulkasHeaderDelegate._(
      safeArea: safeArea,
      themeColors: themeColors,
      title: title,
      intro: intro,
      min: min,
      max: max < min ? min : max,
      blockHeight: block,
    );
  }

  @override
  double get minExtent => _min;

  @override
  double get maxExtent => _max;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    // Persentase scroll (0.0 = full expand bawah, 1.0 = full collapsed atas)
    final range = maxExtent - minExtent;
    double percent = range <= 0 ? 0.0 : (shrinkOffset / range).clamp(0.0, 1.0);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: themeColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 1. Icon Background (Menghilang saat scroll naik)
          Positioned(
            right: -20,
            bottom: -20,
            child: Opacity(
              opacity: 0.15 * (1 - percent),
              child: const Icon(
                Icons.kitchen_rounded,
                size: 140,
                color: Colors.white,
              ),
            ),
          ),

          // 2. Tombol Back Custom (Bulat semi-transparan, Fix Posisi)
          Positioned(
            top: safeArea + 12, // Ini patokan posisi tombol back
            left: 16,
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  // Background bulat transparan
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ),
          ),

          // 3. Judul & Deskripsi Bergerak (Dari Bawah-Kiri ke Samping Kanan Tombol Back)
          Positioned(
            // Bergerak dari kiri (16) ke kanan tombol back (sekitar 60)
            left: Tween<double>(begin: 16.0, end: 60.0).transform(percent),

            // DIUBAH: Nilai "begin" dikurangi agar judul naik lebih dekat ke tombol Back
            // Sebelumnya (maxExtent - 85.0), sekarang diset fix safeArea + 65.0
            // Expanded: anchored to the bottom of the header, so it is always
            // below the back button whatever the text height is.
            top: Tween<double>(
                    begin: maxExtent - _bottom - _blockHeight,
                    end: safeArea + 10.0)
                .transform(percent),

            right: 16, // Membatasi lebar agar text tidak tembus layar kanan
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Judul
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    // Ukuran mengecil perlahan
                    fontSize: Tween<double>(begin: 24.0, end: 18.0)
                        .transform(percent),
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(
                    height:
                        Tween<double>(begin: 6.0, end: 2.0).transform(percent)),
                // Deskripsi (Mengecil tapi TIDAK hilang / opacity tetap)
                Text(
                  intro,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    // Ukuran mengecil agar muat di atas saat collapsed
                    fontSize: Tween<double>(begin: 12.0, end: 10.0)
                        .transform(percent),
                    color: Colors.white.withValues(alpha: 0.85),
                    // Line height (jarak antar baris) disesuaikan saat mengecil
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _KulkasHeaderDelegate oldDelegate) {
    return maxExtent != oldDelegate.maxExtent ||
        minExtent != oldDelegate.minExtent ||
        safeArea != oldDelegate.safeArea ||
        title != oldDelegate.title ||
        intro != oldDelegate.intro ||
        themeColors != oldDelegate.themeColors;
  }
}
