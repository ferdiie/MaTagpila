// lib/features/receipt/data/receipt_matcher.dart
//
// Matches receipt lines to catalog products and works out the price change.
// Pure Dart (fuzzywuzzy only) so the matching rules can be tested directly.

import 'package:fuzzywuzzy/fuzzywuzzy.dart';

import '../../shared/models/price_item_model.dart';
import '../models/price_suggestion.dart';
import '../models/receipt_line.dart';

class _Match {
  final PriceItem product;
  final int score;
  const _Match(this.product, this.score);
}

class ReceiptMatcher {
  const ReceiptMatcher();

  /// Abbreviations suppliers print that stores spell out in full, and the
  /// other way round. Applied to both sides before scoring so "COKE 1.5L"
  /// still matches "Coca-Cola 1.5 Liter".
  static const Map<String, String> _synonyms = {
    'coke': 'cocacola',
    'cocacola': 'cocacola',
    'ltr': 'l',
    'liter': 'l',
    'litre': 'l',
    'lit': 'l',
    'gms': 'g',
    'gm': 'g',
    'gr': 'g',
    'grams': 'g',
    'gram': 'g',
    'kgs': 'kg',
    'kilo': 'kg',
    'kilos': 'kg',
    'pcs': 'pc',
    'piece': 'pc',
    'pieces': 'pc',
    'pck': 'pack',
    'pkt': 'pack',
    'btl': 'bottle',
    'sct': 'sachet',
    'sachets': 'sachet',
    'reg': 'regular',
    'sml': 'small',
    'lrg': 'large',
    'choco': 'chocolate',
  };

  /// Multi-word brand spellings, collapsed to the single token the map above
  /// uses. Applied after punctuation is stripped, so "Coca-Cola", "Coca Cola"
  /// and "Coke" all end up as `cocacola`.
  static const Map<String, String> _phraseSynonyms = {
    'coca cola': 'cocacola',
    'del monte': 'delmonte',
    'lucky me': 'luckyme',
    'bear brand': 'bearbrand',
    'san miguel': 'sanmiguel',
  };

  /// Lower-cases, drops punctuation, and expands the abbreviations above.
  /// Digits are kept — "155" in "Sardines 155g" is a real distinguisher.
  static String normalize(String raw) {
    var s = raw.toLowerCase();
    s = s.replaceAll(RegExp(r'[^a-z0-9\s]'), ' ');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();

    // Brand names that suppliers print as one word and shops write as two
    // (or the reverse) are collapsed before tokenising, so the single-token
    // synonyms below can reach them.
    _phraseSynonyms.forEach((phrase, replacement) {
      s = s.replaceAll(phrase, replacement);
    });

    final tokens = s
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .map((t) => _synonyms[t] ?? t)
        .toList();
    return tokens.join(' ');
  }

  /// Best catalog match for [receiptName], or null if nothing scored above
  /// [PriceMath.minimumMatchScore].
  _Match? _bestMatch(String receiptName, List<PriceItem> catalog) {
    if (catalog.isEmpty) return null;
    final needle = normalize(receiptName);
    if (needle.isEmpty) return null;

    _Match? best;
    for (final product in catalog) {
      final hay = normalize(product.name);
      if (hay.isEmpty) continue;

      // weightedRatio handles length differences; tokenSetRatio handles word
      // order and extra words ("Coke 1.5L" vs "Softdrinks Coke 1.5L Bottle").
      // The better of the two is the score, which suits short product names.
      final score = [
        weightedRatio(needle, hay),
        tokenSetRatio(needle, hay),
      ].reduce((a, b) => a > b ? a : b);

      if (best == null || score > best.score) {
        best = _Match(product, score);
      }
    }

    if (best == null || best.score < PriceMath.minimumMatchScore) return null;
    return best;
  }

  /// Builds one suggestion per receipt line, in receipt order.
  List<PriceSuggestion> suggest({
    required List<ReceiptLine> lines,
    required List<PriceItem> catalog,
  }) {
    return lines.map((line) => suggestOne(line: line, catalog: catalog))
        .toList();
  }

  PriceSuggestion suggestOne({
    required ReceiptLine line,
    required List<PriceItem> catalog,
  }) {
    final match = _bestMatch(line.name, catalog);

    if (match == null) {
      return PriceSuggestion(
        line: line,
        product: null,
        matchScore: 0,
        status: SuggestionStatus.unmatched,
        previousCost: null,
        newCost: line.unitCost,
        currentPrice: null,
        suggestedPrice: null,
      );
    }

    final product = match.product;
    final previousCost = product.cost;
    final currentPrice = product.price;
    final newCost = line.unitCost;

    final suggested = PriceMath.suggestPrice(
      previousCost: previousCost,
      currentPrice: currentPrice,
      newCost: newCost,
    );

    final status = suggested == null
        ? SuggestionStatus.baseline
        : PriceMath.classify(
            currentPrice: currentPrice,
            suggestedPrice: suggested,
          );

    return PriceSuggestion(
      line: line,
      product: product,
      matchScore: match.score,
      status: status,
      previousCost: previousCost,
      newCost: newCost,
      currentPrice: currentPrice,
      suggestedPrice: suggested,
    );
  }
}
