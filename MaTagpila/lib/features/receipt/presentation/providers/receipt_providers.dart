// lib/features/receipt/presentation/providers/receipt_providers.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../shared/services/firestore_services.dart';
import '../../data/receipt_price_service.dart';

part 'receipt_providers.g.dart';

@riverpod
ReceiptPriceService receiptPriceService(Ref ref) {
  return ReceiptPriceService(ref.watch(firebaseFirestoreProvider));
}

/// Past receipt scans for the signed-in owner's store, newest first.
@riverpod
Stream<List<Map<String, dynamic>>> receiptScanHistory(Ref ref) {
  final storeId = ref.watch(effectiveStoreIdProvider);
  if (storeId.isEmpty) return const Stream.empty();
  return ref.watch(receiptPriceServiceProvider).watchScans(storeId);
}
