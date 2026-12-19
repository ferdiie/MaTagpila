// test/notes_list_parser_test.dart
//
// Line rules for importing a product list pasted from a phone's Notes app,
// plus the loose name matching that pasted lists reconcile with.

import 'package:flutter_test/flutter_test.dart';
import 'package:matagpila/features/import/data/notes_list_parser.dart';
import 'package:matagpila/features/import/data/product_import_service.dart';
import 'package:matagpila/features/import/models/import_row.dart';
import 'package:matagpila/features/shared/models/price_item_model.dart';

PriceItem product({
  required String id,
  required String name,
  required double price,
  String category = 'Others',
}) {
  final now = DateTime(2026, 1, 1);
  return PriceItem(
    id: id,
    name: name,
    nameLower: name.toLowerCase(),
    price: price,
    unit: 'pc',
    category: category,
    store: 'Test Store',
    addedBy: 'owner@example.com',
    updatedAt: now,
    createdAt: now,
  );
}

void main() {
  const parser = NotesListParser();

  ImportRow only(String line, {NotesListParser p = parser}) {
    final result = p.parse(line);
    expect(result.fatalError, isNull, reason: 'line: $line');
    expect(result.rows, hasLength(1), reason: 'line: $line');
    return result.rows.single;
  }

  void expectProduct(String line, String name, double price) {
    final row = only(line);
    expect(row.status, isNot(ImportStatus.error),
        reason: '"$line" → ${row.message}');
    expect(row.name, name, reason: 'line: $line');
    expect(row.price, price, reason: 'line: $line');
  }

  group('reading a line', () {
    test('price is the last number; sizes stay in the name', () {
      expectProduct('Coke 1.5L 75', 'Coke 1.5L', 75);
      expectProduct('Bear Brand 33g 12', 'Bear Brand 33g', 12);
      expectProduct('Lucky Me pancit canton 15', 'Lucky Me pancit canton', 15);
      expectProduct('3 in 1 coffee 10', '3 in 1 coffee', 10);
      expectProduct('C2 green tea 20', 'C2 green tea', 20);
    });

    test('accepts the separators people type', () {
      expectProduct('Coke 1.5L - 75', 'Coke 1.5L', 75);
      expectProduct('Coke 1.5L = 75', 'Coke 1.5L', 75);
      expectProduct('Coke 1.5L: 75', 'Coke 1.5L', 75);
      expectProduct('Coke 1.5L — 75', 'Coke 1.5L', 75);
      expectProduct('Coke 1.5L ... 75', 'Coke 1.5L', 75);
      expectProduct('Coke 1.5L @75', 'Coke 1.5L', 75);
      expectProduct('Coke 1.5L-75', 'Coke 1.5L', 75);
    });

    test('accepts peso signs and words', () {
      expectProduct('Sardinas ₱25.50', 'Sardinas', 25.5);
      expectProduct('Sardinas P25', 'Sardinas', 25);
      expectProduct('Sardinas p 25', 'Sardinas', 25);
      expectProduct('Sardinas 25 pesos', 'Sardinas', 25);
      expectProduct('Sardinas 25php', 'Sardinas', 25);
      expectProduct('Sardinas PHP 25.00', 'Sardinas', 25);
    });

    test('a "P" inside a name is not a peso sign', () {
      expectProduct('Pepsi 1.5L 70', 'Pepsi 1.5L', 70);
      expectProduct('Palmolive 8', 'Palmolive', 8);
    });

    test('ignores per-unit words after the price', () {
      expectProduct('Sugar 50/kg', 'Sugar', 50);
      expectProduct('Candy 1 each', 'Candy', 1);
      expectProduct('Itlog 9 per piece', 'Itlog', 9);
      expectProduct('Milk tea 25 ea.', 'Milk tea', 25);
    });

    test('reads thousands and decimal commas', () {
      expectProduct('Rice sack 1,250', 'Rice sack', 1250);
      expectProduct('Rice sack 1,250.50', 'Rice sack', 1250.5);
      expectProduct('Chocolate 12,50', 'Chocolate', 12.5);
    });

    test('strips bullets, numbering and checklist boxes', () {
      expectProduct('- Coke 75', 'Coke', 75);
      expectProduct('• Coke 75', 'Coke', 75);
      expectProduct('1. Coke 75', 'Coke', 75);
      expectProduct('12) Coke 75', 'Coke', 75);
      expectProduct('☐ Coke 75', 'Coke', 75);
      expectProduct('- [ ] Coke 75', 'Coke', 75);
      expectProduct('- [x] Coke 75', 'Coke', 75);
    });

    test('tidies spacing, including non-breaking spaces', () {
      expectProduct('  Coke   1.5L    75  ', 'Coke 1.5L', 75);
      expectProduct('Coke\u00a01.5L\u00a075', 'Coke 1.5L', 75);
    });

    test('row number is the line number in the note', () {
      final rows = parser.parse('\nCoke 75\n\nSprite 70').rows;
      expect(rows.map((r) => r.rowNumber), [2, 4]);
    });

    test('handles Windows and old Mac line endings', () {
      expect(parser.parse('Coke 75\r\nSprite 70\rRoyal 70').rows, hasLength(3));
    });
  });

  group('lines that cannot be read', () {
    test('a line with no number is an error, not a heading', () {
      final row = only('Coke');
      expect(row.status, ImportStatus.error);
      expect(row.message, contains('No price'));
      expect(row.selected, isFalse);
    });

    test('a number that is part of the name is not a price', () {
      final row = only('Coke 1.5L');
      expect(row.status, ImportStatus.error);
      expect(row.message, contains('No price'));
    });

    test('a price with no name', () {
      expect(only('75').message, 'Missing product name');
      expect(only('₱ 75').message, 'Missing product name');
    });

    test('zero and absurd prices', () {
      expect(only('Coke 0').message, 'Price must be greater than 0');
      expect(only('Coke 9999999').message, 'Price looks too large');
    });

    test('a repeated product is flagged, ignoring spacing and case', () {
      final rows = parser.parse('Coke 1.5L 75\ncoke 1.5 L 80').rows;
      expect(rows[0].status, isNot(ImportStatus.error));
      expect(rows[1].status, ImportStatus.error);
      expect(rows[1].message, 'Same product as line 1');
    });

    test('1.5L and 15L are different products', () {
      final rows = parser.parse('Coke 1.5L 75\nCoke 15L 500').rows;
      expect(rows.every((r) => r.status != ImportStatus.error), isTrue);
    });

    test('empty paste and headings-only lists fail with guidance', () {
      expect(parser.parse('   \n  ').fatalError, 'Paste your list first.');
      expect(parser.parse('Drinks:\nSnacks:').fatalError,
          startsWith('No products found'));
    });
  });

  group('headings', () {
    test('a heading sets the category of the lines under it', () {
      final rows = parser.parse(
        'Drinks:\nCoke 75\nSprite 70\n\nDe lata\nSardinas 25\n',
      ).rows;
      expect(rows.map((r) => r.category),
          ['Beverages', 'Beverages', 'Canned Goods']);
    });

    test('exact category names work without a colon', () {
      expect(parser.parse('Snacks\nPiattos 20').rows.single.category, 'Snacks');
    });

    test('products before any heading have no category', () {
      expect(parser.parse('Coke 75').rows.single.category, isNull);
    });

    test('an unknown heading clears the category instead of guessing', () {
      final rows = parser.parse('Drinks:\nCoke 75\nBago:\nWidget 10').rows;
      expect(rows[0].category, 'Beverages');
      expect(rows[1].category, isNull);
    });
  });

  group('cost before price (optional)', () {
    const withCost = NotesListParser(costBeforePrice: true);

    test('two trailing numbers are cost then price', () {
      final row = only('Coke 1.5L 60 75', p: withCost);
      expect(row.name, 'Coke 1.5L');
      expect(row.cost, 60);
      expect(row.price, 75);
    });

    test('one number is still just the price', () {
      final row = only('Coke 1.5L 75', p: withCost);
      expect(row.cost, isNull);
      expect(row.price, 75);
    });

    test('off by default: the extra number stays in the name', () {
      final row = only('Lucky Me 555 15');
      expect(row.name, 'Lucky Me 555');
      expect(row.cost, isNull);
      expect(row.price, 15);
    });
  });

  group('looseNameKey', () {
    test('ignores case, spacing and punctuation', () {
      expect(looseNameKey('Coke 1.5L'), looseNameKey('coke 1.5 L'));
      expect(looseNameKey('Coke 1.5L'), looseNameKey('COKE-1.5L'));
      expect(looseNameKey('Pancit Canton'), looseNameKey('pancit-canton'));
    });

    test('keeps decimal points between digits', () {
      expect(looseNameKey('Coke 1.5L'), isNot(looseNameKey('Coke 15L')));
    });

    test('keeps non-English letters', () {
      expect(looseNameKey('Piña juice'), 'piñajuice');
    });
  });

  group('reconcile with loose names', () {
    final catalog = [
      product(id: 'coke', name: 'Coke 1.5L', price: 70),
      product(id: 'canton', name: 'Lucky Me Pancit Canton', price: 15),
    ];

    test('matches an existing product despite spacing and case', () {
      final rows = parser.parse('coke 1.5 L 75').rows;
      final result = ProductImportService.reconcile(
          rows: rows, catalog: catalog, looseNames: true);
      expect(result.single.status, ImportStatus.update);
      expect(result.single.matchedId, 'coke');
      expect(result.single.message, startsWith('Matches "Coke 1.5L"'));
    });

    test('an exact match does not get a "Matches" note', () {
      final rows = parser.parse('Coke 1.5L 75').rows;
      final result = ProductImportService.reconcile(
          rows: rows, catalog: catalog, looseNames: true);
      expect(result.single.message, isNot(contains('Matches')));
    });

    test('unchanged loose match still says what it matched', () {
      final rows = parser.parse('lucky me pancit-canton 15').rows;
      final result = ProductImportService.reconcile(
          rows: rows, catalog: catalog, looseNames: true);
      expect(result.single.status, ImportStatus.unchanged);
      expect(result.single.message, contains('Lucky Me Pancit Canton'));
    });

    test('spreadsheets keep exact matching', () {
      final rows = parser.parse('coke 1.5 L 75').rows;
      final result =
          ProductImportService.reconcile(rows: rows, catalog: catalog);
      expect(result.single.status, ImportStatus.newProduct);
    });

    test('an ambiguous loose key matches nothing', () {
      final dupes = [
        product(id: 'a', name: 'Coke 1.5L', price: 70),
        product(id: 'b', name: 'COKE 1.5 L', price: 72),
      ];
      final rows = parser.parse('coke-1.5l 75').rows;
      final result = ProductImportService.reconcile(
          rows: rows, catalog: dupes, looseNames: true);
      expect(result.single.status, ImportStatus.newProduct);
    });
  });
}
