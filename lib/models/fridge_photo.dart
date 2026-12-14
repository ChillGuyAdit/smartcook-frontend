/// Foto sebuah bahan di kulkas: hanya path berkas di perangkat dan
/// keterangannya. Gambarnya sendiri disimpan sebagai berkas, bukan di database.
class FridgePhoto {
  const FridgePhoto({
    required this.itemId,
    required this.path,
    required this.source,
    required this.takenAt,
  });

  final String itemId;
  final String path;

  /// 'camera' atau 'gallery'.
  final String source;
  final DateTime takenAt;

  factory FridgePhoto.fromMap(Map<String, Object?> m) => FridgePhoto(
        itemId: (m['item_id'] ?? '').toString(),
        path: (m['path'] ?? '').toString(),
        source: (m['source'] ?? 'gallery').toString(),
        takenAt:
            DateTime.fromMillisecondsSinceEpoch((m['taken_at'] as int?) ?? 0),
      );

  Map<String, Object?> toMap() => {
        'item_id': itemId,
        'path': path,
        'source': source,
        'taken_at': takenAt.millisecondsSinceEpoch,
      };
}
