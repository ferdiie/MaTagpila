// lib/features/receipt/data/receipt_price_service.dart
//
// Writes the price changes the owner approved on the receipt-review screen,
// and keeps a record of the scan that caused them.

import 'package:cloud_firestore/cloud_firestore.dart';

/// One approved change, as the review screen hands it over.
class ApprovedPriceChange {
  final String productId;
  final String productName;

  /// Cost read from the receipt — always written.
  final double newCost;
  final double? previousCost;

  /// Null means "record the cost but leave the shelf price alone" — the
  /// baseline case, and what unticked price rows fall back to.
  final double? newPrice;
  final double? previousPrice;

  const ApprovedPriceChange({
    required this.productId,
    required this.productName,
    required this.newCost,
    required this.previousCost,
    required this.newPrice,
    required this.previousPrice,
  });

  bool get changesPrice => newPrice != null && newPrice != previousPrice;

  Map<String, dynamic> toAuditMap() => {
        'productId': productId,
        'name': productName,
        'previousCost': previousCost,
        'newCost': newCost,
        'previousPrice': previousPrice,
        'newPrice': newPrice,
        'priceChanged': changesPrice,
      };
}

/// Outcome of applying a scan, for the confirmation message.
class ReceiptApplyResult {
  final int pricesChanged;
  final int costsRecorded;
  final String scanId;

  const ReceiptApplyResult({
    required this.pricesChanged,
    required this.costsRecorded,
    required this.scanId,
  });
}

class ReceiptPriceService {
  final FirebaseFirestore _firestore;

  ReceiptPriceService(this._firestore);

  /// Firestore allows 500 operations per batch; this leaves room for the
  /// scan record that is written alongside them.
  static const int _batchLimit = 450;

  /// Applies [changes] to the catalog and records the scan.
  ///
  /// Every change writes `cost`; only changes carrying a [newPrice] touch
  /// `price`. Writes are batched so a scan either lands in full or not at all
  /// (per batch), which keeps cost and price from drifting apart.
  Future<ReceiptApplyResult> applyChanges({
    required String storeId,
    required String updatedBy,
    required List<ApprovedPriceChange> changes,
    String? supplier,
    double? receiptTotal,
  }) async {
    if (storeId.isEmpty) {
      throw ArgumentError('storeId is required to apply receipt changes.');
    }

    final scanRef = _firestore.collection('receiptScans').doc();
    var pricesChanged = 0;

    for (var start = 0; start < changes.length; start += _batchLimit) {
      final end = (start + _batchLimit).clamp(0, changes.length);
      final slice = changes.sublist(start, end);
      final batch = _firestore.batch();

      for (final change in slice) {
        final update = <String, dynamic>{
          'cost': change.newCost,
          'costUpdatedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': updatedBy,
        };
        if (change.changesPrice) {
          update['price'] = change.newPrice;
          pricesChanged++;
        }
        batch.update(
          _firestore.collection('prices').doc(change.productId),
          update,
        );
      }
      await batch.commit();
    }

    // The audit record is written last, so it only ever describes writes that
    // actually succeeded.
    await scanRef.set({
      'storeId': storeId,
      'supplier': supplier,
      'receiptTotal': receiptTotal,
      'lineCount': changes.length,
      'pricesChanged': pricesChanged,
      'costsRecorded': changes.length,
      'changes': changes.map((c) => c.toAuditMap()).toList(),
      'scannedBy': updatedBy,
      'scannedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    });

    return ReceiptApplyResult(
      pricesChanged: pricesChanged,
      costsRecorded: changes.length,
      scanId: scanRef.id,
    );
  }

  /// Past scans for a store, newest first — backs the scan history list.
  Stream<List<Map<String, dynamic>>> watchScans(String storeId, {int limit = 30}) {
    if (storeId.isEmpty) return Stream.value(const []);
    return _firestore
        .collection('receiptScans')
        .where('storeId', isEqualTo: storeId)
        .orderBy('scannedAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((s) => s.docs.map((d) => {'id': d.id, ...d.data()}).toList());
  }
}
