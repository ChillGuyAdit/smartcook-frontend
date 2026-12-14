import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/fridge_photo.dart';
import 'local_database.dart';

enum PhotoSource { camera, gallery }

/// Hasil satu kali mengambil foto. Setiap kemungkinan punya jalur sendiri di
/// layar: berhasil, dibatalkan pengguna, izin ditolak, atau gagal.
sealed class PhotoResult {
  const PhotoResult();
}

class PhotoSaved extends PhotoResult {
  const PhotoSaved(this.photo);
  final FridgePhoto photo;
}

class PhotoCancelled extends PhotoResult {
  const PhotoCancelled();
}

class PhotoDenied extends PhotoResult {
  const PhotoDenied(this.source);
  final PhotoSource source;
}

class PhotoUnavailable extends PhotoResult {
  const PhotoUnavailable();
}

class PhotoFailed extends PhotoResult {
  const PhotoFailed(this.message);
  final String message;
}

/// Pintu ke kamera dan galeri. Dipisah supaya tes bisa menggantinya.
abstract class PhotoPicker {
  /// Mengembalikan path berkas sementara, atau null bila pengguna membatalkan.
  Future<String?> pick(PhotoSource source);
}

class DevicePhotoPicker implements PhotoPicker {
  const DevicePhotoPicker();

  @override
  Future<String?> pick(PhotoSource source) async {
    final file = await ImagePicker().pickImage(
      source: source == PhotoSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      maxWidth: 1280,
      imageQuality: 80,
    );
    return file?.path;
  }
}

/// Mengambil foto bahan dengan kamera atau galeri, menyalinnya ke folder
/// aplikasi, lalu mencatat path-nya di SQLite.
class PhotoService {
  PhotoService({
    PhotoPicker? picker,
    Future<Directory> Function()? directory,
  })  : _picker = picker ?? const DevicePhotoPicker(),
        _directory = directory ?? getApplicationDocumentsDirectory;

  static const lastSourceKey = 'fridge_photo_last_source';

  final PhotoPicker _picker;
  final Future<Directory> Function() _directory;

  /// Sumber yang terakhir dipakai (SharedPreferences), untuk urutan menu.
  Future<PhotoSource> lastSource() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(lastSourceKey) == 'camera'
        ? PhotoSource.camera
        : PhotoSource.gallery;
  }

  Future<PhotoResult> capture(String itemId, PhotoSource source) async {
    final String? temp;
    try {
      temp = await _picker.pick(source);
    } on PlatformException catch (e) {
      // image_picker melapor begini saat izin kamera atau galeri ditolak.
      if (e.code == 'camera_access_denied' || e.code == 'photo_access_denied') {
        return PhotoDenied(source);
      }
      if (e.code == 'no_available_camera') return const PhotoUnavailable();
      return PhotoFailed(e.message ?? e.code);
    } catch (e) {
      return PhotoFailed(e.toString());
    }
    if (temp == null) return const PhotoCancelled();

    try {
      final dir = Directory(p.join((await _directory()).path, 'fridge_photos'));
      await dir.create(recursive: true);
      final target = p.join(dir.path,
          '${_safe(itemId)}-${DateTime.now().millisecondsSinceEpoch}.jpg');
      await File(temp).copy(target);

      final old = await LocalDatabase.fridgePhoto(itemId);
      final photo = FridgePhoto(
        itemId: itemId,
        path: target,
        source: source.name,
        takenAt: DateTime.now(),
      );
      await LocalDatabase.saveFridgePhoto(photo);
      if (old != null && old.path != target) _deleteFile(old.path);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(lastSourceKey, source.name);
      return PhotoSaved(photo);
    } catch (e) {
      return PhotoFailed(e.toString());
    }
  }

  Future<void> remove(String itemId) async {
    final old = await LocalDatabase.fridgePhoto(itemId);
    await LocalDatabase.deleteFridgePhoto(itemId);
    if (old != null) _deleteFile(old.path);
  }

  /// Foto yang berkasnya sudah hilang (misalnya dibersihkan sistem) dibuang.
  Future<Map<String, String>> load() async {
    final out = <String, String>{};
    for (final photo in await LocalDatabase.fridgePhotos()) {
      if (File(photo.path).existsSync()) {
        out[photo.itemId] = photo.path;
      } else {
        await LocalDatabase.deleteFridgePhoto(photo.itemId);
      }
    }
    return out;
  }

  static String _safe(String id) =>
      id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  static void _deleteFile(String path) {
    try {
      File(path).deleteSync();
    } catch (_) {}
  }
}
