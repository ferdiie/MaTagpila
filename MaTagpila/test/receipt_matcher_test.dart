// test/receipt_matcher_test.dart
//
// Fuzzy matching of receipt lines to catalog products, and the suggestion
// each match produces.

import 'package:flutter_test/flutter_test.dart';
import 'package:matagpila/features/receipt/data/receipt_matcher.dart';
import 'package:matagpila/features/receipt/models/price_suggestion.dart';
import 'package:matagpila/features/receipt/models/receipt_line.dart';
import 'package:matagpila/features/shared/models/price_item_model.dart';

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

ReceiptLine line(String name, double unitCost, {int quantity = 1}) {
  return ReceiptLine(
    lineNumber: 1,
    rawText: '$name $unitCost',
    name: name,
    quantity: quantity,
    lineAmount: unitCost * quantity,
    unitCost: unitCost,
    quantityWasPrinted: quantity > 1,
  );
}

void main() {
  const matcher = ReceiptMatcher();

  group('normalize', () {
    test('lower-cases and drops punctuation', () {
      expect(ReceiptMatcher.normalize('Tide Bar, 55g!'), 'tide bar 55g');
    });

    test('keeps digits, which distinguish pack sizes', () {
      expect(ReceiptMatcher.normalize('Sardines 155g'), contains('155'));
    });

    test('expands common supplier abbreviations', () {
      expect(ReceiptMatcher.normalize('TIDE 5 PCS'), 'tide 5 pc');
      expect(ReceiptMatcher.normalize('NESTLE 500 GMS'), 'nestle 500 g');
    });

    test('collapses "Coca-Cola" and "Coke" to the same token', () {
      expect(ReceiptMatcher.normalize('Coca-Cola 1.5L'),
          ReceiptMatcher.normalize('Coke 1.5L'));
    });
  });

  group('matching', () {
    final catalog = [
      product(id: 'p1', name: 'Coke 1.5L', price: 75, cost: 62),
      product(id: 'p2', name: 'Lucky Me Pancit Canton', price: 17, cost: 14),
      product(id: 'p3', name: 'Bear Brand 33g', price: 12),
    ];

    test('matches an exact name', () {
      final s = matcher.suggestOne(
          line: line('Coke 1.5L', 65), catalog: catalog);
      expect(s.product?.id, 'p1');
      expect(s.matchScore, 100);
      expect(s.isConfident, isTrue);
    });

    test('matches despite case and punctuation differences', () {
      final s = matcher.suggestOne(
          line: line('COKE 1.5L', 65), catalog: catalog);
      expect(s.product?.id, 'p1');
      expect(s.isConfident, isTrue);
    });

    test('matches a shortened supplier name to the fuller catalog name', () {
      final s = matcher.suggestOne(
          line: line('LUCKY ME PANCIT', 15), catalog: catalog);
      expect(s.product?.id, 'p2');
    });

    test('reports no match when nothing is close', () {
      final s = matcher.suggestOne(
          line: line('MOTOR OIL 1L', 320), catalog: catalog);
      expect(s.status, SuggestionStatus.unmatched);
      expect(s.product, isNull);
      expect(s.suggestedPrice, isNull);
    });

    test('an empty catalog matches nothing', () {
      final s = matcher.suggestOne(line: line('Coke 1.5L', 65), catalog: []);
      expect(s.status, SuggestionStatus.unmatched);
    });
  });

  group('suggestions', () {
    final catalog = [
      product(id: 'p1', name: 'Coke 1.5L', price: 75, cost: 62),
      product(id: 'p3', name: 'Bear Brand 33g', price: 12),
    ];

    test('a higher cost raises the price by the same pesos', () {
      // Profit was 75 - 62 = 13. New cost 68 → price 81.
      final s = matcher.suggestOne(
          line: line('Coke 1.5L', 68), catalog: catalog);
      expect(s.status, SuggestionStatus.increase);
      expect(s.suggestedPrice, 81.00);
      expect(s.preservedProfit, closeTo(13, 0.001));
      expect(s.priceDelta, closeTo(6, 0.001));
      expect(s.costDelta, closeTo(6, 0.001));
    });

    test('a lower cost lowers the price by the same pesos', () {
      final s = matcher.suggestOne(
          line: line('Coke 1.5L', 58), catalog: catalog);
      expect(s.status, SuggestionStatus.decrease);
      expect(s.suggestedPrice, 71.00);
    });

    test('an unchanged cost leaves the price alone', () {
      final s = matcher.suggestOne(
          line: line('Coke 1.5L', 62), catalog: catalog);
      expect(s.status, SuggestionStatus.unchanged);
      expect(s.changesPrice, isFalse);
    });

    test('a product with no recorded cost only sets a baseline', () {
      final s = matcher.suggestOne(
          line: line('Bear Brand 33g', 10), catalog: catalog);
      expect(s.status, SuggestionStatus.baseline);
      expect(s.previousCost, isNull);
      expect(s.newCost, 10);
      expect(s.suggestedPrice, isNull);
      expect(s.changesPrice, isFalse);
    });

    test('uses unit cost, not the line total, for a multi-pack line', () {
      // 10 bought for 680 → 68 each, so the same +6 move as above.
      final s = matcher.suggestOne(
        line: line('Coke 1.5L', 68, quantity: 10),
        catalog: catalog,
      );
      expect(s.line.lineAmount, 680);
      expect(s.newCost, 68);
      expect(s.suggestedPrice, 81.00);
    });

    test('flags a suggestion that would sell at or below cost', () {
      final thin = [product(id: 'x', name: 'Thin Margin', price: 50, cost: 49)];
      final s = matcher.suggestOne(
          line: line('Thin Margin', 60), catalog: thin);
      // Profit of 1 is preserved → 61, which is above cost, so no warning.
      expect(s.suggestedPrice, 61.00);
      expect(s.sellsAtLoss, isFalse);

      final losing = [product(id: 'y', name: 'Loss Leader', price: 40, cost: 45)];
      final s2 = matcher.suggestOne(
          line: line('Loss Leader', 50), catalog: losing);
      expect(s2.suggestedPrice, 45.00);
      expect(s2.sellsAtLoss, isTrue);
    });

    test('suggest() returns one row per receipt line, in order', () {
      final result = matcher.suggest(
        lines: [
          line('Coke 1.5L', 68),
          line('Bear Brand 33g', 10),
          line('Unknown Thing', 5),
        ],
        catalog: catalog,
      );
      expect(result, hasLength(3));
      expect(result[0].status, SuggestionStatus.increase);
      expect(result[1].status, SuggestionStatus.baseline);
      expect(result[2].status, SuggestionStatus.unmatched);
    });
  });
}
