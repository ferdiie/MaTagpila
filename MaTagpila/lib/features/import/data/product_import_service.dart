// lib/features/import/data/product_import_service.dart
//
// Reconciles parsed spreadsheet rows against the live catalog, then writes
// the ones the owner approved.

import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart';

import '../../shared/models/price_item_model.dart';
import '../models/import_row.dart';
import 'spreadsheet_parser.dart';

/// Totals for the preview screen's summary bar.
class ImportSummary {
  final int toCreate;
  final int toUpdate;
  final int unchanged;
  final int errors;

  const ImportSummary({
    required this.toCreate,
    required this.toUpdate,
    required this.unchanged,
    required this.errors,
  });

  int get selectable => toCreate + toUpdate;
}

/// What actually got written.
class ImportResult {
  final int created;
  final int updated;

  const ImportResult({required this.created, required this.updated});

  int get total => created + updated;
}

class ProductImportService {
  final FirebaseFirestore _firestore;

  ProductImportService(this._firestore);

  /// Firestore caps a batch at 500 operations.
  static const int _batchLimit = 450;

  // ── reconciliation ─────────────────────────────────────────────────────

  /// Decides, for each parsed row, whether it creates, updates, or does
  /// nothing — by matching product names against [catalog].
  ///
  /// Matching is an exact comparison on the trimmed, lower-cased name, the
  /// same key the catalog already indexes as `nameLower`. Fuzzy matching is
  /// deliberately not used here: a spreadsheet is typed deliberately, and a
  /// near-miss silently overwriting the wrong product's price would be worse
  /// than creating a duplicate the owner can see and delete.
  ///
  /// [looseNames] is for lists typed by hand in a Notes app, where
  /// "coke 1.5 L" means the catalog's "Coke 1.5L". When an exact match fails,
  /// it falls back to [looseNameKey], which ignores case, spacing and
  /// punctuation, and says which product it matched so the owner can check.
  /// A loose key shared by two catalog products matches neither.
  static List<ImportRow> reconcile({
    required List<ImportRow> rows,
    required List<PriceItem> catalog,
    bool looseNames = false,
  }) {
    final byName = <String, PriceItem>{};
    final byLooseName = <String, PriceItem?>{};
    for (final item in catalog) {
      final key = item.name.trim().toLowerCase();
      if (key.isNotEmpty) byName.putIfAbsent(key, () => item);
      if (looseNames) {
        final loose = looseNameKey(item.name);
        if (loose.isEmpty) continue;
        // null marks an ambiguous key: two products would both match.
        byLooseName[loose] =
            byLooseName.containsKey(loose) ? null : item;
      }
    }

    return rows.map((row) {
      if (row.status == ImportStatus.error) return row;

      var existing = byName[row.name.trim().toLowerCase()];
      var matchNote = '';
      if (existing == null && looseNames) {
        existing = byLooseName[looseNameKey(row.name)];
        if (existing != null) matchNote = 'Matches "${existing.name}" · ';
      }
      if (existing == null) {
        return row.copyWith(
          status: ImportStatus.newProduct,
          message: 'Will be added',
          selected: true,
        );
      }

      final priceChanged =
          row.price != null && !_sameMoney(row.price!, existing.price);
      final costChanged = row.cost != null &&
          (existing.cost == null || !_sameMoney(row.cost!, existing.cost!));
      // A null unit/category means the file did not mention it, which is not
      // a change — only a supplied, different value counts.
      final unitChanged = row.unit != null && row.unit != existing.unit;
      final categoryChanged =
          row.category != null && row.category != existing.category;

      if (!priceChanged && !costChanged && !unitChanged && !categoryChanged) {
        return row.copyWith(
          status: ImportStatus.unchanged,
          message: '${matchNote}Already up to date',
          matchedId: existing.id,
          currentPrice: existing.price,
          currentCost: existing.cost,
          selected: false,
        );
      }

      final parts = <String>[];
      if (priceChanged) {
        parts.add('₱${existing.price.toStringAsFixed(2)} → '
            '₱${row.price!.toStringAsFixed(2)}');
      }
      if (costChanged) {
        final from = existing.cost == null
            ? 'no cost'
            : '₱${existing.cost!.toStringAsFixed(2)}';
        parts.add('cost $from → ₱${row.cost!.toStringAsFixed(2)}');
      }
      if (unitChanged) parts.add('unit ${existing.unit} → ${row.unit}');
      if (categoryChanged) {
        parts.add('category ${existing.category} → ${row.category}');
      }

      return row.copyWith(
        status: ImportStatus.update,
        message: '$matchNote${parts.join(' · ')}',
        matchedId: existing.id,
        currentPrice: existing.price,
        currentCost: existing.cost,
        selected: true,
      );
    }).toList();
  }

  static bool _sameMoney(double a, double b) => (a - b).abs() < 0.005;

  static ImportSummary summarise(List<ImportRow> rows) => ImportSummary(
        toCreate:
            rows.where((r) => r.status == ImportStatus.newProduct).length,
        toUpdate: rows.where((r) => r.status == ImportStatus.update).length,
        unchanged:
            rows.where((r) => r.status == ImportStatus.unchanged).length,
        errors: rows.where((r) => r.status == ImportStatus.error).length,
      );

  // ── writing ────────────────────────────────────────────────────────────

  /// Writes every ticked, applicable row. Error and unchanged rows are
  /// ignored even if somehow ticked.
  Future<ImportResult> commit({
    required List<ImportRow> rows,
    required String storeId,
    required String storeName,
    required String addedBy,
  }) async {
    if (storeId.isEmpty) {
      throw ArgumentError('storeId is required to import products.');
    }

    final applicable =
        rows.where((r) => r.selected && r.isApplicable).toList();
    if (applicable.isEmpty) return const ImportResult(created: 0, updated: 0);

    var created = 0;
    var updated = 0;

    for (var start = 0; start < applicable.length; start += _batchLimit) {
      final end = (start + _batchLimit).clamp(0, applicable.length);
      final slice = applicable.sublist(start, end);
      final batch = _firestore.batch();

      for (final row in slice) {
        if (row.status == ImportStatus.newProduct) {
          final ref = _firestore.collection('prices').doc();
          batch.set(ref, {
            'name': row.name,
            'nameLower': row.name.toLowerCase(),
            'price': row.price,
            if (row.cost != null) 'cost': row.cost,
            if (row.cost != null)
              'costUpdatedAt': FieldValue.serverTimestamp(),
            // Defaults belong on create only.
            'unit': row.unit ?? SpreadsheetParser.defaultUnit,
            'category': row.category ?? SpreadsheetParser.defaultCategory,
            'store': storeName,
            'storeId': storeId,
            'barcode': row.barcode,
            'imageUrl': null,
            // The rules require addedBy to equal the caller's email on create.
            'addedBy': addedBy,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
            'source': 'import',
          });
          created++;
        } else {
          final ref = _firestore.collection('prices').doc(row.matchedId);
          batch.update(ref, {
            'price': row.price,
            if (row.cost != null) 'cost': row.cost,
            if (row.cost != null)
              'costUpdatedAt': FieldValue.serverTimestamp(),
            // Only written when the file actually supplied them, so a
            // price-only sheet cannot reset a product's unit or category.
            if (row.unit != null) 'unit': row.unit,
            if (row.category != null) 'category': row.category,
            if (row.barcode != null) 'barcode': row.barcode,
            'updatedAt': FieldValue.serverTimestamp(),
            'updatedBy': addedBy,
          });
          updated++;
        }
      }
      await batch.commit();
    }

    return ImportResult(created: created, updated: updated);
  }

  // ── template ───────────────────────────────────────────────────────────

  /// Builds the .xlsx starter file offered on the import screen, so owners
  /// start from headings the parser is guaranteed to understand.
  static Uint8List buildTemplate() {
    final book = Excel.createExcel();
    final name = book.getDefaultSheet() ?? 'Sheet1';
    book.rename(name, 'Products');
    final sheet = book['Products'];

    sheet.appendRow([
      TextCellValue('Name'),
      TextCellValue('Price'),
      TextCellValue('Cost'),
      TextCellValue('Unit'),
      TextCellValue('Category'),
      TextCellValue('Barcode'),
    ]);

    // Sample rows, chosen to show that Cost and Barcode may be left blank.
    sheet.appendRow([
      TextCellValue('Coke 1.5L'),
      const DoubleCellValue(75),
      const DoubleCellValue(62),
      TextCellValue('bottle'),
      TextCellValue('Beverages'),
      TextCellValue('4800001'),
    ]);
    sheet.appendRow([
      TextCellValue('Lucky Me Pancit Canton'),
      const DoubleCellValue(17),
      const DoubleCellValue(14),
      TextCellValue('pack'),
      TextCellValue('Food Grocery'),
      TextCellValue(''),
    ]);
    sheet.appendRow([
      TextCellValue('Bear Brand 33g'),
      const DoubleCellValue(12),
      TextCellValue(''),
      TextCellValue('sachet'),
      TextCellValue('Powdered Sachets'),
      TextCellValue(''),
    ]);

    final encoded = book.encode();
    if (encoded == null) {
      throw StateError('Could not build the template file.');
    }
    return Uint8List.fromList(encoded);
  }
}
