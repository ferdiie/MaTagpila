// lib/features/shared/models/price_item_model.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

class PriceItem extends Equatable {
  final String id;
  final String name;
  final String nameLower;
  final double price;

  /// Last known wholesale cost per unit, in pesos.
  ///
  /// Null for products that have never been through a receipt scan or an
  /// import that supplied a cost — the catalog started life storing only the
  /// selling price. The repricing rule needs this to know what profit to
  /// preserve, so a product with no cost gets a baseline on its first scan
  /// instead of a price change.
  final double? cost;

  /// When [cost] was last written. Null whenever [cost] is null.
  final DateTime? costUpdatedAt;

  final String unit;
  final String category;
  final String store;
  final String addedBy;
  final String? barcode;
  final String? imageUrl;
  final DateTime updatedAt;
  final DateTime createdAt;

  const PriceItem({
    required this.id,
    required this.name,
    required this.nameLower,
    required this.price,
    this.cost,
    this.costUpdatedAt,
    required this.unit,
    required this.category,
    required this.store,
    required this.addedBy,
    this.barcode,
    this.imageUrl,
    required this.updatedAt,
    required this.createdAt,
  });

  /// Peso profit earned per unit, when a cost is on record.
  double? get profit => cost == null ? null : price - cost!;

  /// Profit as a percentage of cost, when a cost is on record.
  double? get marginPercent {
    final c = cost;
    if (c == null || c <= 0) return null;
    return ((price - c) / c) * 100;
  }

  factory PriceItem.fromMap(String id, Map<String, dynamic> data) {
    DateTime toDate(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v) ?? DateTime.now();
      return DateTime.now();
    }

    DateTime? toDateOrNull(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    return PriceItem(
      id: id,
      name: (data['name'] ?? '') as String,
      nameLower: (data['nameLower'] ?? '') as String,
      price: (data['price'] as num?)?.toDouble() ?? 0,
      cost: (data['cost'] as num?)?.toDouble(),
      costUpdatedAt: toDateOrNull(data['costUpdatedAt']),
      unit: (data['unit'] ?? 'pc') as String,
      category: (data['category'] ?? 'General') as String,
      store: (data['store'] ?? '') as String,
      addedBy: (data['addedBy'] ?? '') as String,
      barcode: data['barcode'] as String?,
      imageUrl: data['imageUrl'] as String?,
      updatedAt: toDate(data['updatedAt']),
      createdAt: toDate(data['createdAt']),
    );
  }

  factory PriceItem.fromSnapshot(DocumentSnapshot<Map<String, dynamic>> doc) {
    return PriceItem.fromMap(doc.id, doc.data() ?? {});
  }

  @override
  List<Object?> get props =>
      [id, name, price, cost, unit, category, store, addedBy, updatedAt];
}
