// test/receipt_parser_test.dart
//
// Exercises the receipt heuristics against the layouts Philippine
// wholesaler receipts actually print.

import 'package:flutter_test/flutter_test.dart';
import 'package:matagpila/features/receipt/data/receipt_parser.dart';
import 'package:matagpila/features/receipt/models/receipt_line.dart';

void main() {
  const parser = ReceiptParser();

  ReceiptLine lineNamed(ParsedReceipt r, String name) =>
      r.lines.firstWhere((l) => l.name == name,
          orElse: () => throw StateError(
              'No line named "$name". Got: ${r.lines.map((l) => l.name).toList()}'));

  group('full receipt', () {
    // Columns: NAME  QTY  UNIT PRICE  AMOUNT, with some lines missing the
    // middle columns — the common Puregold/Metro shape.
    const receipt = '''
PUREGOLD PRICE CLUB INC
NORTH EDSA BRANCH
TIN 004-844-938-000

COKE 1.5L                2    48.00    96.00
LUCKY ME PANCIT CANTON  10     8.50    85.00
NESCAFE 3IN1 SACHET                    12.50
SARDINES 155                           25.00

TOTAL                                 218.50
CASH                                  300.00
CHANGE                                 81.50
THANK YOU COME AGAIN
''';

    test('finds exactly the four product lines', () {
      final result = parser.parse(receipt);
      expect(result.lines, hasLength(4));
    });

    test('reads qty, unit price and amount from a three-number line', () {
      final coke = lineNamed(parser.parse(receipt), 'COKE 1.5L');
      expect(coke.quantity, 2);
      expect(coke.unitCost, 48.00);
      expect(coke.lineAmount, 96.00);
      expect(coke.quantityWasPrinted, isTrue);
    });

    test('handles a two-digit quantity', () {
      final pancit =
          lineNamed(parser.parse(receipt), 'LUCKY ME PANCIT CANTON');
      expect(pancit.quantity, 10);
      expect(pancit.unitCost, 8.50);
      expect(pancit.lineAmount, 85.00);
    });

    test('defaults to quantity 1 when none is printed', () {
      final nescafe = lineNamed(parser.parse(receipt), 'NESCAFE 3IN1 SACHET');
      expect(nescafe.quantity, 1);
      expect(nescafe.unitCost, 12.50);
      expect(nescafe.quantityWasPrinted, isFalse);
    });

    test('does not mistake a pack size in the name for a quantity', () {
      // "SARDINES 155" is a 155g tin, not 155 pieces.
      final sardines = lineNamed(parser.parse(receipt), 'SARDINES 155');
      expect(sardines.quantity, 1);
      expect(sardines.unitCost, 25.00);
    });

    test('reads the printed total and reconciles it with the lines', () {
      final result = parser.parse(receipt);
      expect(result.printedTotal, 218.50);
      expect(result.parsedTotal, closeTo(218.50, 0.001));
      expect(result.totalsAgree, isTrue);
    });

    test('picks up the supplier name', () {
      expect(parser.parse(receipt).supplier, 'PUREGOLD PRICE CLUB INC');
    });

    test('skips cash, change and total lines', () {
      final names = parser.parse(receipt).lines.map((l) => l.name).toList();
      expect(names, isNot(contains('TOTAL')));
      expect(names, isNot(contains('CASH')));
      expect(names, isNot(contains('CHANGE')));
    });
  });

  group('line shapes', () {
    test('joins a product name wrapped onto the next line', () {
      final result = parser.parse('''
SUPER MARKET
BEAR BRAND 33G
    5    12.00    60.00
''');
      expect(result.lines, hasLength(1));
      expect(result.lines.single.name, 'BEAR BRAND 33G');
      expect(result.lines.single.quantity, 5);
      expect(result.lines.single.unitCost, 12.00);
    });

    test('reads the "2 @ 48.00" quantity notation', () {
      final result = parser.parse('''
SM HYPERMARKET
COKE 1.5L
2 @ 48.00    96.00
''');
      expect(result.lines, hasLength(1));
      final line = result.lines.single;
      expect(line.name, 'COKE 1.5L');
      expect(line.quantity, 2);
      expect(line.unitCost, 48.00);
      expect(line.lineAmount, 96.00);
    });

    test('reads a quantity printed before the name', () {
      final result = parser.parse('''
METRO GAISANO
3 TIDE BAR 55.50
''');
      expect(result.lines, hasLength(1));
      expect(result.lines.single.name, 'TIDE BAR');
      expect(result.lines.single.quantity, 3);
      expect(result.lines.single.unitCost, closeTo(18.50, 0.001));
    });

    test('strips a leading barcode or item code from the name', () {
      final result = parser.parse('''
DISTRIBUTOR
4800016644 NESCAFE 3IN1   12.50
''');
      expect(result.lines.single.name, 'NESCAFE 3IN1');
    });

    test('ignores a VAT flag printed after the amount', () {
      final result = parser.parse('''
S AND R
COKE 1.5L   2   48.00   96.00 V
''');
      expect(result.lines.single.lineAmount, 96.00);
      expect(result.lines.single.quantity, 2);
    });

    test('reads thousands separators', () {
      final result = parser.parse('''
WHOLESALER
RICE SACK 25KG    1,350.00
''');
      expect(result.lines.single.lineAmount, 1350.00);
    });

    test('keeps a decimal pack size out of the money reading', () {
      // "1.5" must not be read as a peso amount — only two-decimal tokens are.
      final result = parser.parse('''
STORE
COKE 1.5L    75.00
''');
      expect(result.lines.single.name, 'COKE 1.5L');
      expect(result.lines.single.lineAmount, 75.00);
    });
  });

  group('noise filtering', () {
    test('keeps products whose names contain a noise keyword as a substring',
        () {
      // Regression guard: substring matching would drop all three of these.
      // TINAPA contains "TIN", CASHEW contains "CASH", BLESSED contains "LESS".
      final result = parser.parse('''
PALENGKE SUPPLY
TINAPA MEDIUM     50.00
CASHEW NUTS 100G  85.00
BLESSED BREAD     20.00
''');
      final names = result.lines.map((l) => l.name).toList();
      expect(names, contains('TINAPA MEDIUM'));
      expect(names, contains('CASHEW NUTS 100G'));
      expect(names, contains('BLESSED BREAD'));
    });

    test('still drops the real noise lines those keywords come from', () {
      final result = parser.parse('''
STORE NAME
TIN 123-456-789-000
VATABLE SALES      100.00
LESS SENIOR DISC    20.00
CASH               100.00
''');
      expect(result.lines, isEmpty);
    });

    test('flags a receipt whose lines do not add up to the printed total', () {
      final result = parser.parse('''
STORE
ITEM ONE     50.00
ITEM TWO     30.00
TOTAL       200.00
''');
      expect(result.totalsAgree, isFalse);
    });
  });

  group('degenerate input', () {
    test('empty text yields an empty receipt', () {
      expect(parser.parse('').lines, isEmpty);
      expect(parser.parse('   \n  \n').lines, isEmpty);
    });

    test('text with no amounts yields no lines', () {
      expect(parser.parse('JUST SOME WORDS\nAND MORE WORDS').lines, isEmpty);
    });

    test('a line with an amount but no name is skipped', () {
      final result = parser.parse('STORE NAME\n1   99.00\n');
      expect(result.lines, isEmpty);
    });
  });
}
