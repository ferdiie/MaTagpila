// lib/features/receipt/models/price_suggestion.dart
import 'package:equatable/equatable.dart';

import '../../shared/models/price_item_model.dart';
import 'receipt_line.dart';

/// What the app proposes to do about one receipt line.
enum SuggestionStatus {
  /// Supplier cost went up — selling price must rise to hold the same profit.
  increase,

  /// Supplier cost went down — selling price can drop and still earn the same.
  decrease,

  /// Cost is unchanged, so the price is already right.
  unchanged,

  /// Matched a product, but the catalog has never recorded a cost for it, so
  /// there is no profit to preserve. The scan records the cost as a baseline
  /// and leaves the price alone; the next scan can compute a real change.
  baseline,

  /// No product in the catalog looked close enough to this receipt line.
  unmatched,
}

/// One row on the receipt-review screen: a parsed receipt line, the catalog
/// product it was matched to, and the price change that follows from it.
class PriceSuggestion extends Equatable {
  final ReceiptLine line;

  /// Null when [status] is [SuggestionStatus.unmatched].
  final PriceItem? product;

  /// Fuzzy-match score 0–100 against the matched product's name.
  final int matchScore;

  final SuggestionStatus status;

  /// Cost the catalog had on record before this scan. Null on first scan.
  final double? previousCost;

  /// Cost read off the receipt — what the owner just paid per piece.
  final double newCost;

  /// Price currently shown to shoppers. Null when unmatched.
  final double? currentPrice;

  /// Price the peso-profit rule arrives at. Null when unmatched or baseline.
  final double? suggestedPrice;

  const PriceSuggestion({
    required this.line,
    required this.product,
    required this.matchScore,
    required this.status,
    required this.previousCost,
    required this.newCost,
    required this.currentPrice,
    required this.suggestedPrice,
  });

  /// Peso profit per piece that the suggestion preserves.
  double? get preservedProfit {
    final price = currentPrice;
    final cost = previousCost;
    if (price == null || cost == null) return null;
    return (price - cost);
  }

  /// How much the shelf price moves, in pesos. Positive = increase.
  double get priceDelta {
    final from = currentPrice;
    final to = suggestedPrice;
    if (from == null || to == null) return 0;
    return to - from;
  }

  /// How much the supplier cost moved, in pesos.
  double? get costDelta {
    final from = previousCost;
    if (from == null) return null;
    return newCost - from;
  }

  /// True when the suggested price would sell the item at or below cost —
  /// always worth surfacing before the owner applies it.
  bool get sellsAtLoss {
    final price = suggestedPrice ?? currentPrice;
    if (price == null) return false;
    return price <= newCost;
  }

  /// True when the match is good enough to tick by default.
  bool get isConfident => matchScore >= PriceMath.confidentMatchScore;

  /// Only these statuses actually write a new price.
  bool get changesPrice =>
      status == SuggestionStatus.increase ||
      status == SuggestionStatus.decrease;

  PriceSuggestion copyWith({double? suggestedPrice}) => PriceSuggestion(
        line: line,
        product: product,
        matchScore: matchScore,
        status: status,
        previousCost: previousCost,
        newCost: newCost,
        currentPrice: currentPrice,
        suggestedPrice: suggestedPrice ?? this.suggestedPrice,
      );

  @override
  List<Object?> get props =>
      [line, product?.id, matchScore, status, previousCost, newCost,
       currentPrice, suggestedPrice];
}

/// The repricing rule, kept separate from Firebase and Flutter so it can be
/// tested directly. See test/price_math_test.dart.
///
/// Rule in use: **keep the same peso profit**. If a product earned ₱10 per
/// piece before, it still earns ₱10 after the supplier changes their price.
///
///   newPrice = newCost + (currentPrice − previousCost)
///
/// The alternative — holding a fixed markup percentage — makes the peso
/// profit drift upward as costs rise, which is harder to explain to a
/// sari-sari owner pricing goods by hand.
class PriceMath {
  const PriceMath._();

  /// At or above this fuzzy score a match is ticked automatically.
  static const int confidentMatchScore = 85;

  /// Below this score the line is reported as unmatched rather than guessed.
  static const int minimumMatchScore = 60;

  /// Prices below this gap are treated as "no real change" — OCR noise and
  /// centavo rounding should not rewrite the whole catalog.
  static const double changeEpsilon = 0.01;

  /// Applies the peso-profit rule. Returns null when there is no recorded
  /// cost to derive a profit from.
  static double? suggestPrice({
    required double? previousCost,
    required double currentPrice,
    required double newCost,
  }) {
    if (previousCost == null) return null;
    final profit = currentPrice - previousCost;
    return round2(newCost + profit);
  }

  static double round2(double v) => (v * 100).round() / 100;

  /// Classifies the move once a suggested price is known.
  static SuggestionStatus classify({
    required double? currentPrice,
    required double? suggestedPrice,
  }) {
    if (currentPrice == null || suggestedPrice == null) {
      return SuggestionStatus.baseline;
    }
    final delta = suggestedPrice - currentPrice;
    if (delta.abs() < changeEpsilon) return SuggestionStatus.unchanged;
    return delta > 0 ? SuggestionStatus.increase : SuggestionStatus.decrease;
  }
}
