import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartcook/controllers/fridge_controller.dart';
import 'package:smartcook/service/local_database.dart';
import 'package:smartcook/service/photo_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakePicker implements PhotoPicker {
  _FakePicker(this.onPick);
  final Future<String?> Function(PhotoSource) onPick;
  @override
  Future<String?> pick(PhotoSource source) => onPick(source);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tmp;
  late File source;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDatabase.close();
    LocalDatabase.pathOverride = inMemoryDatabasePath;
    tmp = await Directory.systemTemp.createTemp('photo_test');
    source = File('${tmp.path}/source.jpg')..writeAsBytesSync([1, 2, 3]);
  });
  tearDown(() async {
    await LocalDatabase.close();
    await tmp.delete(recursive: true);
  });

  PhotoService service(Future<String?> Function(PhotoSource) pick) =>
      PhotoService(picker: _FakePicker(pick), directory: () async => tmp);

  test('berhasil: berkas disalin, path masuk SQLite, sumber diingat', () async {
    final s = service((_) async => source.path);
    final r = await s.capture('a1', PhotoSource.camera);
    expect(r, isA<PhotoSaved>());
    final path = (r as PhotoSaved).photo.path;
    expect(File(path).existsSync(), isTrue);
    expect(path, contains('fridge_photos'));
    expect((await LocalDatabase.fridgePhoto('a1'))!.path, path);
    expect(await s.lastSource(), PhotoSource.camera);
    expect(await s.load(), {'a1': path});
  });

  test('foto baru menggantikan yang lama dan berkas lama dihapus', () async {
    final s = service((_) async => source.path);
    final first = (await s.capture('a1', PhotoSource.gallery) as PhotoSaved);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final second = (await s.capture('a1', PhotoSource.gallery) as PhotoSaved);
    expect(File(first.photo.path).existsSync(), isFalse);
    expect(File(second.photo.path).existsSync(), isTrue);
    expect((await LocalDatabase.fridgePhotos()).length, 1);
  });

  test('dibatalkan: tidak ada yang disimpan', () async {
    final r =
        await service((_) async => null).capture('a1', PhotoSource.camera);
    expect(r, isA<PhotoCancelled>());
    expect(await LocalDatabase.fridgePhotos(), isEmpty);
  });

  test('izin kamera ditolak', () async {
    final r = await service(
            (_) async => throw PlatformException(code: 'camera_access_denied'))
        .capture('a1', PhotoSource.camera);
    expect(r, isA<PhotoDenied>());
    expect((r as PhotoDenied).source, PhotoSource.camera);
  });

  test('perangkat tanpa kamera', () async {
    final r = await service(
            (_) async => throw PlatformException(code: 'no_available_camera'))
        .capture('a1', PhotoSource.camera);
    expect(r, isA<PhotoUnavailable>());
  });

  test('kesalahan lain dan berkas hilang menjadi PhotoFailed', () async {
    final a = await service((_) async => throw PlatformException(code: 'x'))
        .capture('a1', PhotoSource.gallery);
    expect(a, isA<PhotoFailed>());
    final b = await service((_) async => '${tmp.path}/tidak-ada.jpg')
        .capture('a1', PhotoSource.gallery);
    expect(b, isA<PhotoFailed>());
    expect(await LocalDatabase.fridgePhotos(), isEmpty);
  });

  test('hapus foto menghapus baris dan berkas; foto hilang dibersihkan',
      () async {
    final s = service((_) async => source.path);
    final saved = await s.capture('a1', PhotoSource.camera) as PhotoSaved;
    await s.remove('a1');
    expect(File(saved.photo.path).existsSync(), isFalse);
    expect(await LocalDatabase.fridgePhotos(), isEmpty);

    final again = await s.capture('a2', PhotoSource.camera) as PhotoSaved;
    File(again.photo.path).deleteSync();
    expect(await s.load(), isEmpty);
    expect(await LocalDatabase.fridgePhotos(), isEmpty);
  });

  test('controller: foto tampil lewat photoPaths dan hilang saat dihapus',
      () async {
    final c = FridgeController(photoService: service((_) async => source.path));
    final r = await c.attachPhoto('a1', PhotoSource.gallery);
    expect(r, isA<PhotoSaved>());
    expect(c.photoPaths.containsKey('a1'), isTrue);
    expect(c.busyPhotoIds, isEmpty);
    await c.removePhoto('a1');
    expect(c.photoPaths, isEmpty);
  });
}
