import 'dart:async';

import 'package:get/get.dart';
import 'package:smartcook/core/l10n/strings.dart';
import 'package:smartcook/models/fridge_item.dart';
import 'package:smartcook/service/api_service.dart';
import 'package:smartcook/service/fridge_repository.dart';
import 'package:smartcook/service/offline_cache_service.dart';
import 'package:smartcook/service/offline_manager.dart';
import 'package:smartcook/service/photo_service.dart';

/// State of the fridge page (GetX): the list, loading and error flags, search
/// and filters, and the CRUD calls. The page only draws what is here.
class FridgeController extends GetxController {
  FridgeController({
    this.repository = const FridgeRepository(),
    this.onError,
    PhotoService? photoService,
  }) : photos = photoService ?? PhotoService();

  final FridgeRepository repository;
  final PhotoService photos;

  /// Shows a message to the user (the page passes a SnackBar).
  final void Function(String? message)? onError;

  /// Upper bound of the "maximum stock" filter; starts at "no limit".
  static const int noLimit = 1 << 30;

  final items = <FridgeItem>[].obs;
  final isLoading = true.obs;
  final loadFailed = false.obs;
  final searchQuery = ''.obs;
  final maxStock = noLimit.obs;
  final sortOption = 'Terbanyak'.obs;
  final expiredFilter = 'Semua'.obs;

  /// Items hidden on screen whose DELETE waits for the Undo window to pass.
  final pendingIds = <String>{}.obs;
  final Map<String, Timer> _timers = {};

  /// Foto bahan: id bahan -> path berkas di perangkat.
  final photoPaths = <String, String>{}.obs;

  /// Bahan yang fotonya sedang diproses (menampilkan indikator).
  final busyPhotoIds = <String>{}.obs;

  @override
  void onInit() {
    super.onInit();
    load();
    loadPhotos();
  }

  @override
  void onClose() {
    // Leaving the page commits deletes that were still waiting for Undo.
    for (final id in _timers.keys.toList()) {
      _timers.remove(id)?.cancel();
      commitDelete(id);
    }
    super.onClose();
  }

  Future<void> loadPhotos() async {
    try {
      final found = await photos.load();
      if (isClosed) return;
      photoPaths.assignAll(found);
    } catch (_) {
      // Foto hanya pelengkap; daftar tetap tampil tanpanya.
    }
  }

  /// Mengambil foto untuk [id]. Hasilnya dikembalikan agar halaman memilih
  /// pesan yang tepat (izin ditolak, dibatalkan, gagal).
  Future<PhotoResult> attachPhoto(String id, PhotoSource source) async {
    busyPhotoIds.add(id);
    try {
      final result = await photos.capture(id, source);
      if (!isClosed && result is PhotoSaved) {
        photoPaths[id] = result.photo.path;
      }
      return result;
    } finally {
      busyPhotoIds.remove(id);
    }
  }

  Future<void> removePhoto(String id) async {
    await photos.remove(id);
    photoPaths.remove(id);
  }

  Future<void> load({bool silent = false}) async {
    if (!silent) isLoading.value = true;
    final res = await repository.fetch();
    if (isClosed) return;

    // A failed request must not look like an empty fridge: keep what was on
    // screen and say that loading failed.
    if (!res.success) {
      // Offline: show the last copy saved in SQLite when nothing is on screen.
      if (items.isEmpty) {
        final raw = await OfflineCacheService.getFridge();
        if (isClosed) return;
        if (raw.isNotEmpty) items.assignAll(_parse(raw));
      }
      loadFailed.value = true;
      isLoading.value = false;
      return;
    }

    final data = res.data;
    if (data is List) {
      final raw = [
        for (final e in data)
          if (e is Map) Map<String, dynamic>.from(e)
      ];
      await OfflineCacheService.saveFridge(raw);
      if (isClosed) return;
      items.assignAll(_parse(raw));
    } else {
      items.clear();
    }
    loadFailed.value = false;
    isLoading.value = false;
  }

  List<FridgeItem> _parse(List<Map<String, dynamic>> raw) => [
        for (final e in raw)
          FridgeItem.fromJson(e, fallbackName: currentStrings.ingredientWord)
      ];

  /// Search, filters and sort applied to [items].
  List<FridgeItem> get visibleItems {
    final query = searchQuery.value.toLowerCase();
    final filter = expiredFilter.value;
    final list = items.where((item) {
      if (pendingIds.contains(item.id)) return false;
      if (!item.name.toLowerCase().contains(query)) return false;
      if (item.quantity > maxStock.value) return false;
      if (filter == 'Semua') return true;
      // Items without an expiry date can never match an expiry filter.
      final days = item.daysLeft();
      if (days == null) return false;
      return switch (filter) {
        'Kadaluarsa' => days < 0,
        '< 3 Hari' => days >= 0 && days <= 3,
        '< 7 Hari' => days >= 0 && days <= 7,
        _ => true,
      };
    }).toList();

    list.sort((a, b) {
      if (sortOption.value == 'Kadaluarsa') {
        final da = a.expiredDate, db = b.expiredDate;
        if (da != null && db != null) return da.compareTo(db);
        if (da != null) return -1; // dated items first
        return db != null ? 1 : 0;
      }
      final c = a.quantity.compareTo(b.quantity);
      return sortOption.value == 'Terbanyak' ? -c : c;
    });
    return list;
  }

  /// (expired, expiring within 3 days) among the items on screen.
  (int, int) get expiryCounts {
    var expired = 0, soon = 0;
    for (final item in items) {
      if (pendingIds.contains(item.id)) continue;
      final d = item.daysLeft();
      if (d == null) continue;
      if (d < 0) {
        expired++;
      } else if (d <= 3) {
        soon++;
      }
    }
    return (expired, soon);
  }

  /// Update. Returns null on success, otherwise the error message ('' when the
  /// server gave none). Offline the change is queued and applied locally.
  Future<String?> updateItem(
      String id, num quantity, String unit, DateTime? expiry) async {
    final body = <String, dynamic>{
      'quantity': quantity,
      'unit': unit,
      // null clears the date; a date is never invented.
      'expired_date': expiry?.toUtc().toIso8601String(),
    };
    final offline = OfflineManager.isOffline.value;
    if (offline) {
      await OfflineCacheService.addPendingOperation(
          method: 'PUT', path: '/api/fridge/$id', body: body);
    } else {
      final res = await repository.update(id, body);
      if (!res.success) return res.message ?? '';
    }
    if (isClosed) return null;
    final i = items.indexWhere((e) => e.id == id);
    if (i >= 0) {
      items[i] = items[i].copyWith(
          quantity: quantity,
          unit: unit,
          expiredDate: expiry,
          clearExpiry: expiry == null);
    }
    if (!offline) load(silent: true);
    return null;
  }

  /// Delete, with a few seconds to undo before anything is sent.
  bool scheduleDelete(String id) {
    if (pendingIds.contains(id)) return false;
    pendingIds.add(id);
    _timers[id] = Timer(const Duration(seconds: 4), () {
      _timers.remove(id);
      commitDelete(id);
    });
    return true;
  }

  void undoDelete(String id) {
    _timers.remove(id)?.cancel();
    pendingIds.remove(id);
  }

  Future<void> commitDelete(String id) async {
    void dropLocal() {
      items.removeWhere((e) => e.id == id);
      pendingIds.remove(id);
    }

    Future<void> queue() => OfflineCacheService.addPendingOperation(
        method: 'DELETE', path: '/api/fridge/$id');

    if (OfflineManager.isOffline.value) {
      dropLocal();
      await queue();
      return;
    }
    final ApiResponse res = await repository.delete(id);
    if (res.success) {
      dropLocal();
      if (!isClosed) load(silent: true);
    } else if (OfflineManager.isOffline.value) {
      dropLocal();
      await queue();
    } else if (!isClosed) {
      // Put it back: the server still has it.
      pendingIds.remove(id);
      onError?.call(res.message);
    }
  }
}
