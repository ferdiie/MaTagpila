// test/spreadsheet_parser_test.dart
//
// Column detection, value coercion and row validation for bulk import,
// plus the reconciliation that decides new / update / unchanged.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:matagpila/features/import/data/product_import_service.dart';
import 'package:matagpila/features/import/data/spreadsheet_parser.dart';
import 'package:matagpila/features/import/models/import_row.dart';
import 'package:matagpila/features/shared/models/price_item_model.dart';

Uint8List csv(String text) => Uint8List.fromList(utf8.encode(text));

PriceItem product({
  required String id,
  required String name,
  required double price,
  double? cost,
}) {
  final now = DateTime(2026, 1, 1);
  return PriceItem(
    id: id,
    name: name,
    nameLower: name.toLowerCase(),
    price: price,
    cost: cost,
    unit: 'pc',
    category: 'Others',
    store: 'Test Store',
    addedBy: 'owner@example.com',
    updatedAt: now,
    createdAt: now,
  );
}

void main() {
  const parser = SpreadsheetParser();

  ImportRow rowNamed(List<ImportRow> rows, String name) =>
      rows.firstWhere((r) => r.name == name);

  group('column detection', () {
    test('reads a straightforward Name/Price sheet', () {
      final result = parser.parse(
        bytes: csv('Name,Price\nCoke 1.5L,75\nBear Brand,12\n'),
        filename: 'products.csv',
      );
      expect(result.fatalError, isNull);
      expect(result.rows, hasLength(2));
      expect(result.rows.first.name, 'Coke 1.5L');
      expect(result.rows.first.price, 75);
    });

    test('accepts alternative headings', () {
      final result = parser.parse(
        bytes: csv('Description,SRP\nCoke 1.5L,75\n'),
        filename: 'products.csv',
      );
      expect(result.fatalError, isNull);
      expect(result.rows.single.price, 75);
    });

    test('accepts Filipino headings', () {
      final result = parser.parse(
        bytes: csv('Pangalan,Presyo\nTinapa,50\n'),
        filename: 'products.csv',
      );
      expect(result.fatalError, isNull);
      expect(result.rows.single.name, 'Tinapa');
      expect(result.rows.single.price, 50);
    });

    test('columns may be in any order', () {
      final result = parser.parse(
        bytes: csv('Category,Price,Barcode,Name,Unit\n'
            'Beverages,75,4800123,Coke 1.5L,bottle\n'),
        filename: 'products.csv',
      );
      final row = result.rows.single;
      expect(row.name, 'Coke 1.5L');
      expect(row.price, 75);
      expect(row.unit, 'bottle');
      expect(row.category, 'Beverages');
      expect(row.barcode, '4800123');
    });

    test('does not confuse a Cost column with the Price column', () {
      // "Buying Price" must map to cost, not price — the looser 'price'
      // keyword would otherwise claim it.
      final result = parser.parse(
        bytes: csv('Name,Buying Price,Selling Price\nCoke 1.5L,62,75\n'),
        filename: 'products.csv',
      );
      final row = result.rows.single;
      expect(row.cost, 62);
      expect(row.price, 75);
    });

    test('skips banner rows above the real header', () {
      final result = parser.parse(
        bytes: csv('MY SARI-SARI STORE\nPrice list 2026\n\n'
            'Name,Price\nCoke 1.5L,75\n'),
        filename: 'products.csv',
      );
      expect(result.fatalError, isNull);
      expect(result.rows, hasLength(1));
      // Row number is the spreadsheet's own, so the owner can find it.
      expect(result.rows.single.rowNumber, 5);
    });

    test('reports a missing name column', () {
      final result = parser.parse(
        bytes: csv('Price,Qty\n75,2\n'),
        filename: 'products.csv',
      );
      expect(result.fatalError, isNotNull);
      expect(result.fatalError, contains('header row'));
    });

    test('reports a file with headings but no rows', () {
      final result = parser.parse(
        bytes: csv('Name,Price\n'),
        filename: 'products.csv',
      );
      expect(result.fatalError, isNotNull);
    });
  });

  group('value parsing', () {
    test('accepts peso signs, commas and spaces in prices', () {
      final result = parser.parse(
        bytes: csv('Name,Price\n'
            'A,₱75.50\n'
            'B,"1,350.00"\n'
            'C,P 48\n'
            'D,48 php\n'),
        filename: 'p.csv',
      );
      expect(rowNamed(result.rows, 'A').price, 75.50);
      expect(rowNamed(result.rows, 'B').price, 1350.00);
      expect(rowNamed(result.rows, 'C').price, 48);
      expect(rowNamed(result.rows, 'D').price, 48);
    });

    test('normalises units onto the app list', () {
      final result = parser.parse(
        bytes: csv('Name,Price,Unit\n'
            'A,10,pieces\n'
            'B,10,KILO\n'
            'C,10,liter\n'
            'D,10,nonsense\n'),
        filename: 'p.csv',
      );
      expect(rowNamed(result.rows, 'A').unit, 'pc');
      expect(rowNamed(result.rows, 'B').unit, 'kg');
      expect(rowNamed(result.rows, 'C').unit, 'L');
      // Unknown units fall back rather than blocking the import.
      expect(rowNamed(result.rows, 'D').unit, 'pc');
    });

    test('leaves unit and category null when the file omits those columns',
        () {
      // Regression guard: these used to default to 'pc'/'Others' at parse
      // time, so importing a Name+Price sheet to fix prices silently reset
      // the unit and category of every product it matched.
      final result = parser.parse(
        bytes: csv('Name,Price\nCoke 1.5L,75\n'),
        filename: 'p.csv',
      );
      expect(result.rows.single.unit, isNull);
      expect(result.rows.single.category, isNull);
    });

    test('leaves unit null when the column exists but the cell is blank', () {
      final result = parser.parse(
        bytes: csv('Name,Price,Unit\nA,10,\n'),
        filename: 'p.csv',
      );
      expect(result.rows.single.unit, isNull);
    });

    test('falls back to Others for an unknown category', () {
      final result = parser.parse(
        bytes: csv('Name,Price,Category\nA,10,Spaceship Parts\n'),
        filename: 'p.csv',
      );
      expect(result.rows.single.category, 'Others');
    });
  });

  group('row validation', () {
    test('flags a missing name', () {
      final result = parser.parse(
        bytes: csv('Name,Price\n,75\nCoke,80\n'),
        filename: 'p.csv',
      );
      final bad = result.rows.firstWhere((r) => r.name.isEmpty);
      expect(bad.status, ImportStatus.error);
      expect(bad.message, contains('name'));
      expect(bad.selected, isFalse);
    });

    test('flags a non-numeric price', () {
      final result = parser.parse(
        bytes: csv('Name,Price\nCoke,abc\n'),
        filename: 'p.csv',
      );
      expect(result.rows.single.status, ImportStatus.error);
      expect(result.rows.single.message, contains('not a number'));
    });

    test('rejects a zero or negative price', () {
      // Firestore rules require price > 0, so these must never be sent.
      final result = parser.parse(
        bytes: csv('Name,Price\nA,0\nB,-5\n'),
        filename: 'p.csv',
      );
      expect(result.rows.every((r) => r.status == ImportStatus.error), isTrue);
    });

    test('flags a duplicate name inside the same file', () {
      final result = parser.parse(
        bytes: csv('Name,Price\nCoke,75\nCoke,80\n'),
        filename: 'p.csv',
      );
      expect(result.rows[0].status, isNot(ImportStatus.error));
      expect(result.rows[1].status, ImportStatus.error);
      expect(result.rows[1].message, contains('Duplicate'));
    });

    test('skips entirely blank rows', () {
      final result = parser.parse(
        bytes: csv('Name,Price\nCoke,75\n,,\nBear Brand,12\n'),
        filename: 'p.csv',
      );
      expect(result.rows, hasLength(2));
    });
  });

  group('xlsx round trip', () {
    test('the generated template parses back cleanly', () {
      // Proves the template's headings are ones the parser understands.
      final bytes = ProductImportService.buildTemplate();
      final result =
          parser.parse(bytes: bytes, filename: 'template.xlsx');

      expect(result.fatalError, isNull);
      expect(result.rows, hasLength(3));
      expect(result.rows.every((r) => r.status != ImportStatus.error), isTrue);

      final coke = rowNamed(result.rows, 'Coke 1.5L');
      expect(coke.price, 75);
      expect(coke.cost, 62);
      expect(coke.unit, 'bottle');
      expect(coke.category, 'Beverages');

      // The third sample row deliberately leaves Cost blank.
      final bear = rowNamed(result.rows, 'Bear Brand 33g');
      expect(bear.cost, isNull);
      expect(bear.price, 12);
    });
  });

  group('reconciliation', () {
    final catalog = [
      product(id: 'p1', name: 'Coke 1.5L', price: 75, cost: 62),
      product(id: 'p2', name: 'Bear Brand 33g', price: 12),
    ];

    List<ImportRow> parseRows(String text) =>
        parser.parse(bytes: csv(text), filename: 'p.csv').rows;

    test('an unknown name is marked new', () {
      final rows = ProductImportService.reconcile(
        rows: parseRows('Name,Price\nNew Thing,30\n'),
        catalog: catalog,
      );
      expect(rows.single.status, ImportStatus.newProduct);
      expect(rows.single.selected, isTrue);
    });

    test('a changed price is marked update and shows the move', () {
      final rows = ProductImportService.reconcile(
        rows: parseRows('Name,Price\nCoke 1.5L,80\n'),
        catalog: catalog,
      );
      expect(rows.single.status, ImportStatus.update);
      expect(rows.single.matchedId, 'p1');
      expect(rows.single.currentPrice, 75);
      expect(rows.single.message, contains('75.00'));
      expect(rows.single.message, contains('80.00'));
    });

    test('an identical price is marked unchanged and left unticked', () {
      final rows = ProductImportService.reconcile(
        rows: parseRows('Name,Price\nCoke 1.5L,75\n'),
        catalog: catalog,
      );
      expect(rows.single.status, ImportStatus.unchanged);
      expect(rows.single.selected, isFalse);
      expect(rows.single.isApplicable, isFalse);
    });

    test('matching ignores case and surrounding spaces', () {
      final rows = ProductImportService.reconcile(
        rows: parseRows('Name,Price\n  COKE 1.5L  ,80\n'),
        catalog: catalog,
      );
      expect(rows.single.status, ImportStatus.update);
      expect(rows.single.matchedId, 'p1');
    });

    test('a price-only sheet does not count a unit or category change', () {
      // The other half of the regression: with unit/category absent, a row
      // whose price already matches must stay "unchanged", not become an
      // update that rewrites those fields.
      final rows = ProductImportService.reconcile(
        rows: parseRows('Name,Price\nCoke 1.5L,75\n'),
        catalog: catalog,
      );
      expect(rows.single.status, ImportStatus.unchanged);
      expect(rows.single.unit, isNull);
      expect(rows.single.category, isNull);
    });

    test('a supplied, different unit does count as an update', () {
      final rows = ProductImportService.reconcile(
        rows: parseRows('Name,Price,Unit\nCoke 1.5L,75,bottle\n'),
        catalog: catalog,
      );
      expect(rows.single.status, ImportStatus.update);
      expect(rows.single.message, contains('unit'));
    });

    test('a new cost alone counts as an update', () {
      final rows = ProductImportService.reconcile(
        rows: parseRows('Name,Price,Cost\nBear Brand 33g,12,9\n'),
        catalog: catalog,
      );
      expect(rows.single.status, ImportStatus.update);
      expect(rows.single.message, contains('cost'));
    });

    test('error rows survive reconciliation untouched', () {
      final rows = ProductImportService.reconcile(
        rows: parseRows('Name,Price\n,75\n'),
        catalog: catalog,
      );
      expect(rows.single.status, ImportStatus.error);
    });

    test('summarise counts each bucket', () {
      final rows = ProductImportService.reconcile(
        rows: parseRows('Name,Price\n'
            'New Thing,30\n'
            'Coke 1.5L,80\n'
            'Bear Brand 33g,12\n'
            ',99\n'),
        catalog: catalog,
      );
      final summary = ProductImportService.summarise(rows);
      expect(summary.toCreate, 1);
      expect(summary.toUpdate, 1);
      expect(summary.unchanged, 1);
      expect(summary.errors, 1);
      expect(summary.selectable, 2);
    });
  });
}

