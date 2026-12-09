import 'package:smartcook/service/api_service.dart';

/// CRUD of the fridge over the REST API. Replaceable in tests and demos.
class FridgeRepository {
  const FridgeRepository({this.loader});

  /// Test seam: where the fridge list comes from.
  final Future<ApiResponse> Function()? loader;

  /// Read: GET /api/fridge
  Future<ApiResponse> fetch() =>
      loader?.call() ?? ApiService.get('/api/fridge');

  /// Create: POST /api/fridge
  Future<ApiResponse> create(Map<String, dynamic> body) =>
      ApiService.post('/api/fridge', body: body, useAuth: true);

  /// Update: PUT /api/fridge/:id
  Future<ApiResponse> update(String id, Map<String, dynamic> body) =>
      ApiService.put('/api/fridge/$id', body: body);

  /// Delete: DELETE /api/fridge/:id
  Future<ApiResponse> delete(String id) => ApiService.delete('/api/fridge/$id');
}
