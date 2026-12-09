/// One ingredient in the user's fridge, as `GET /api/fridge` returns it.
class FridgeItem {
  const FridgeItem({
    required this.id,
    required this.name,
    this.quantity = 0,
    this.unit,
    this.category,
    this.expiredDate,
  });

  final String? id;
  final String name;
  final num quantity;
  final String? unit;
  final String? category;

  /// null means "no expiry date set"; a date is never invented.
  final DateTime? expiredDate;

  /// JSON -> Model.
  factory FridgeItem.fromJson(Map<String, dynamic> json,
      {String fallbackName = ''}) {
    final raw = json['expired_date']?.toString();
    return FridgeItem(
      id: json['_id']?.toString(),
      name:
          (json['ingredient_name'] ?? json['name'] ?? fallbackName).toString(),
      quantity: parseQuantity(json['quantity'] ?? json['qty']),
      unit: json['unit']?.toString(),
      category: json['category']?.toString(),
      expiredDate:
          raw == null || raw.isEmpty ? null : DateTime.tryParse(raw)?.toLocal(),
    );
  }

  /// Model -> JSON, in the shape the API accepts.
  Map<String, dynamic> toJson() => {
        if (id != null) '_id': id,
        'ingredient_name': name,
        'quantity': quantity,
        if (unit != null) 'unit': unit,
        if (category != null) 'category': category,
        if (expiredDate != null)
          'expired_date': expiredDate!.toUtc().toIso8601String(),
      };

  FridgeItem copyWith({
    num? quantity,
    String? unit,
    DateTime? expiredDate,
    bool clearExpiry = false,
  }) =>
      FridgeItem(
        id: id,
        name: name,
        quantity: quantity ?? this.quantity,
        unit: unit ?? this.unit,
        category: category,
        expiredDate: clearExpiry ? null : expiredDate ?? this.expiredDate,
      );

  /// Whole days from today until the expiry date (negative once expired).
  int? daysLeft([DateTime? now]) {
    final exp = expiredDate;
    if (exp == null) return null;
    final n = now ?? DateTime.now();
    return DateTime(exp.year, exp.month, exp.day)
        .difference(DateTime(n.year, n.month, n.day))
        .inDays;
  }

  /// The server may send an int, a double or a string.
  static num parseQuantity(Object? v) {
    if (v is num) return v;
    return num.tryParse(v.toString().replaceAll(',', '.')) ?? 0;
  }
}
