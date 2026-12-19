// lib/features/import/presentation/providers/import_providers.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../shared/services/firestore_services.dart';
import '../../data/product_import_service.dart';

part 'import_providers.g.dart';

@riverpod
ProductImportService productImportService(Ref ref) {
  return ProductImportService(ref.watch(firebaseFirestoreProvider));
}
