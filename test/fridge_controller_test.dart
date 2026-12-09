import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartcook/controllers/fridge_controller.dart';
import 'package:smartcook/models/fridge_item.dart';
import 'package:smartcook/models/recipe.dart';
import 'package:smartcook/service/api_service.dart';
import 'package:smartcook/service/fridge_repository.dart';
import 'package:smartcook/service/local_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeRepo extends FridgeRepository {
  _FakeRepo(this.data);
  final List<Map<String, dynamic>> data;
  final calls = <String>[];
  bool fail = false;

  ApiResponse _res([dynamic d]) =>
      ApiResponse(success: !fail, data: d, message: fail ? 'gagal' : null);

  @override
  Future<ApiResponse> fetch() async => _res(fail ? null : [...data]);

  @override
  Future<ApiResponse> update(String id, Map<String, dynamic> body) async {
    calls.add('PUT $id ${body['quantity']}');
    if (!fail) data.firstWhere((e) => e['_id'] == id).addAll(body);
    return _res();
  }

  @override
  Future<ApiResponse> delete(String id) async {
    calls.add('DELETE $id');
    if (!fail) data.removeWhere((e) => e['_id'] == id);
    return _res();
  }
}

List<Map<String, dynamic>> _sample() => [
      {'_id': 'a', 'ingredient_name': 'Beras', 'quantity': 1000},
      {'_id': 'b', 'ingredient_name': 'Telur', 'quantity': 6},
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDatabase.close();
    LocalDatabase.pathOverride = inMemoryDatabasePath;
  });
  tearDown(LocalDatabase.close);

  test('FridgeItem: JSON -> model -> JSON keeps the values', () {
    final item = FridgeItem.fromJson({
      '_id': '1',
      'ingredient_name': 'Susu',
      'quantity': '1,5',
      'unit': 'liter',
      'expired_date': '2027-01-02T00:00:00.000Z',
    });
    expect(item.quantity, 1.5);
    final back = FridgeItem.fromJson(item.toJson());
    expect(back.name, 'Susu');
    expect(back.unit, 'liter');
    expect(back.expiredDate, item.expiredDate);
    expect(const FridgeItem(id: null, name: 'x').toJson(),
        isNot(contains('expired_date')));
  });

  test('Recipe: toJson then fromJson is the same recipe', () {
    const r = Recipe(id: '9', title: 'Soto', calories: 300, prepTime: 10);
    final back = Recipe.fromJson(r.toJson());
    expect(back.title, 'Soto');
    expect(back.calories, 300);
    expect(back.totalMinutes, 10);
  });

  test('read: load fills the list, search and sort filter it', () async {
    final c = FridgeController(repository: _FakeRepo(_sample()));
    await c.load();
    expect(c.isLoading.value, isFalse);
    expect(c.visibleItems.map((e) => e.name), ['Beras', 'Telur']);
    c.searchQuery.value = 'tel';
    expect(c.visibleItems.single.name, 'Telur');
  });

  test('read failure sets the error flag', () async {
    final c = FridgeController(repository: _FakeRepo(_sample())..fail = true);
    await c.load();
    expect(c.loadFailed.value, isTrue);
    expect(c.items, isEmpty);
  });

  test('update sends PUT and changes the item', () async {
    final repo = _FakeRepo(_sample());
    final c = FridgeController(repository: repo);
    await c.load();
    expect(await c.updateItem('b', 12, 'pcs', null), isNull);
    expect(repo.calls, ['PUT b 12']);
    expect(c.items.firstWhere((e) => e.id == 'b').quantity, 12);
    repo.fail = true;
    expect(await c.updateItem('b', 1, 'pcs', null), 'gagal');
  });

  test('delete: hidden at once, undo restores, commit sends DELETE', () async {
    final repo = _FakeRepo(_sample());
    final c = FridgeController(repository: repo);
    await c.load();
    c.scheduleDelete('a');
    expect(c.visibleItems.single.id, 'b');
    c.undoDelete('a');
    expect(c.visibleItems.length, 2);
    expect(repo.calls, isEmpty);
    await c.commitDelete('a');
    expect(repo.calls, ['DELETE a']);
    expect(c.items.single.id, 'b');
  });

  test('delete refused by the server puts the item back', () async {
    String? shown;
    final repo = _FakeRepo(_sample());
    final c = FridgeController(repository: repo, onError: (m) => shown = m);
    await c.load();
    repo.fail = true;
    c.scheduleDelete('a');
    c.undoDelete('a');
    c.pendingIds.add('a');
    await c.commitDelete('a');
    expect(c.visibleItems.length, 2);
    expect(shown, 'gagal');
  });
}
