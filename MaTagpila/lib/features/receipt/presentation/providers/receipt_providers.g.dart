// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'receipt_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

String _$receiptPriceServiceHash() =>
    r'22e9a55b44688cfc97b51016171cf823b2d5c1ea';

/// See also [receiptPriceService].
@ProviderFor(receiptPriceService)
final receiptPriceServiceProvider =
    AutoDisposeProvider<ReceiptPriceService>.internal(
  receiptPriceService,
  name: r'receiptPriceServiceProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$receiptPriceServiceHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef ReceiptPriceServiceRef = AutoDisposeProviderRef<ReceiptPriceService>;
String _$receiptScanHistoryHash() =>
    r'1118560d89fccb63793680064efec0ec80b515f9';

/// Past receipt scans for the signed-in owner's store, newest first.
///
/// Copied from [receiptScanHistory].
@ProviderFor(receiptScanHistory)
final receiptScanHistoryProvider =
    AutoDisposeStreamProvider<List<Map<String, dynamic>>>.internal(
  receiptScanHistory,
  name: r'receiptScanHistoryProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$receiptScanHistoryHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef ReceiptScanHistoryRef
    = AutoDisposeStreamProviderRef<List<Map<String, dynamic>>>;
// ignore_for_file: type=lint
// ignore_for_file: subtype_of_sealed_class, invalid_use_of_internal_member, invalid_use_of_visible_for_testing_member, deprecated_member_use_from_same_package
