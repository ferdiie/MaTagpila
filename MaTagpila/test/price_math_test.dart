// test/price_math_test.dart
//
// The repricing rule: keep the same peso profit when supplier cost moves.

import 'package:flutter_test/flutter_test.dart';
import 'package:matagpila/features/receipt/models/price_suggestion.dart';

void main() {
  group('suggestPrice — keeps peso profit', () {
    test('cost rises, price rises by the same amount', () {
      // Bought at 40, sold at 50 → 10 profit. New cost 48 → 58.
      final result = PriceMath.suggestPrice(
        previousCost: 40,
        currentPrice: 50,
        newCost: 48,
      );
      expect(result, 58.00);
    });

    test('cost falls, price falls by the same amount', () {
      final result = PriceMath.suggestPrice(
        previousCost: 40,
        currentPrice: 50,
        newCost: 35,
      );
      expect(result, 45.00);
    });

    test('cost unchanged leaves the price alone', () {
      final result = PriceMath.suggestPrice(
        previousCost: 40,
        currentPrice: 50,
        newCost: 40,
      );
      expect(result, 50.00);
    });

    test('the peso profit is preserved exactly, not the margin percent', () {
      // 25% margin at the old cost becomes a smaller percent at the new one —
      // that is the point of this rule, so assert it explicitly.
      const previousCost = 40.0;
      const currentPrice = 50.0;
      const newCost = 80.0;

      final result = PriceMath.suggestPrice(
        previousCost: previousCost,
        currentPrice: currentPrice,
        newCost: newCost,
      )!;

      expect(result - newCost, closeTo(currentPrice - previousCost, 0.001));
      expect(result, 90.00);

      const oldMargin = (currentPrice - previousCost) / previousCost;
      final newMargin = (result - newCost) / newCost;
      expect(newMargin, lessThan(oldMargin));
    });

    test('handles centavo amounts and rounds to two decimals', () {
      final result = PriceMath.suggestPrice(
        previousCost: 8.33,
        currentPrice: 12.50,
        newCost: 9.17,
      );
      expect(result, 13.34);
    });

    test('returns null when no previous cost is on record', () {
      final result = PriceMath.suggestPrice(
        previousCost: null,
        currentPrice: 50,
        newCost: 48,
      );
      expect(result, isNull);
    });

    test('a product sold at a loss keeps that same loss', () {
      // Not a case to silently "fix" — the review screen warns instead.
      final result = PriceMath.suggestPrice(
        previousCost: 50,
        currentPrice: 45,
        newCost: 60,
      );
      expect(result, 55.00);
    });
  });

  group('classify', () {
    test('a higher suggested price is an increase', () {
      expect(
        PriceMath.classify(currentPrice: 50, suggestedPrice: 58),
        SuggestionStatus.increase,
      );
    });

    test('a lower suggested price is a decrease', () {
      expect(
        PriceMath.classify(currentPrice: 50, suggestedPrice: 45),
        SuggestionStatus.decrease,
      );
    });

    test('an identical price is unchanged', () {
      expect(
        PriceMath.classify(currentPrice: 50, suggestedPrice: 50),
        SuggestionStatus.unchanged,
      );
    });

    test('a sub-centavo difference counts as unchanged', () {
      // Guards against a rounding wobble rewriting the whole catalog.
      expect(
        PriceMath.classify(currentPrice: 50, suggestedPrice: 50.001),
        SuggestionStatus.unchanged,
      );
    });

    test('a missing suggested price is a baseline', () {
      expect(
        PriceMath.classify(currentPrice: 50, suggestedPrice: null),
        SuggestionStatus.baseline,
      );
    });
  });

  group('round2', () {
    test('rounds to the nearest centavo', () {
      expect(PriceMath.round2(12.344), 12.34);
      expect(PriceMath.round2(12.345), 12.35);
      expect(PriceMath.round2(12.0), 12.0);
    });
  });
}
