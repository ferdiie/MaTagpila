// lib/features/receipt/data/receipt_parser.dart
//
// Turns the raw text of a supplier receipt into structured line items.
//
// Pure Dart on purpose: no Firebase, no Flutter, no ML Kit. The OCR engine
// hands this class a string and nothing else, which keeps the messy part of
// the feature — the heuristics below — unit-testable. See
// test/receipt_parser_test.dart.
//
// The heuristics are tuned for Philippine wholesaler/mall receipts
// (Puregold, S&R, Metro, SM, small distributors), which print roughly:
//
//   NAME                      QTY   UNIT     AMOUNT
//   COKE 1.5L                   2    48.00    96.00
//   LUCKY ME PANCIT CANTON     10              85.00
//   2 @ 48.00
//
// Nothing here is trusted blindly — every parsed line goes to a review screen
// before it can change a price.

import '../models/receipt_line.dart';

class ReceiptParser {
  const ReceiptParser();

  /// A peso amount: optional thousands separators, exactly two decimals.
  /// `1,234.56`, `96.00`, `8.50`. Deliberately NOT matching `1.5` so that
  /// pack sizes like "COKE 1.5L" survive as part of the product name.
  static final RegExp _money =
      RegExp(r'(?<![\d.,])(\d{1,3}(?:,\d{3})+|\d+)[.,](\d{2})(?![\d.,])');

  /// `2 @ 48.00`, `2 x 48.00`, `2X48.00` — an explicit quantity/unit-price pair.
  static final RegExp _qtyAtPrice = RegExp(
    r'(?<![\d.])(\d{1,4})\s*[@xX\*]\s*(\d{1,3}(?:,\d{3})*|\d+)[.,](\d{2})',
  );

  /// A leading stock-keeping code or barcode we should not treat as the name.
  static final RegExp _leadingItemCode = RegExp(r'^\s*\d{6,}\s*');

  /// Lines that are never products.
  ///
  /// Matched as whole words, not substrings — a substring test would throw
  /// away real stock: TINAPA contains "TIN", CASHEW contains "CASH",
  /// BLESSED contains "LESS". Date and time headings are deliberately absent:
  /// they carry no two-decimal amount, so they are dropped anyway by the
  /// "no money on this line" rule.
  static const List<String> _noiseKeywords = [
    'SUBTOTAL', 'SUB-TOTAL', 'SUB TOTAL', 'TOTAL', 'AMOUNT DUE', 'BALANCE',
    'CASH', 'CHANGE', 'TENDER', 'TENDERED', 'PAYMENT', 'CREDIT', 'DEBIT',
    'CARD', 'VAT', 'VATABLE', 'ZERO RATED', 'ZERO-RATED', 'EXEMPT', 'LESS',
    'DISCOUNT', 'SENIOR', 'PWD', 'POINTS', 'REWARD',
    'TIN', 'BIR', 'PERMIT', 'ACCRED', 'SERIAL', 'SERIES', 'MIN NO',
    'OR NO', 'SI NO', 'INVOICE', 'RECEIPT', 'OFFICIAL',
    'CASHIER', 'TERMINAL', 'POS', 'BRANCH', 'TRANS',
    'THANK', 'WELCOME', 'COME AGAIN', 'CUSTOMER', 'SOLD TO', 'ADDRESS',
    'TEL', 'PHONE', 'CONTACT', 'EMAIL', 'WWW', 'HOTLINE',
    'QTY', 'QUANTITY', 'DESCRIPTION', 'ITEM COUNT', 'NO OF ITEMS',
    'TOTAL ITEMS', 'PRICE', 'AMOUNT', 'UNIT',
    'REF NO', 'APPROVAL', 'AUTH',
  ];

  /// The keyword list above, compiled once into whole-word patterns.
  ///
  /// `\b` is avoided because several keywords end in a non-word character;
  /// explicit lookaround on [A-Z0-9] behaves the same for every entry.
  static final List<RegExp> _noisePatterns = _noiseKeywords
      .map((kw) => RegExp(
            '(?<![A-Z0-9])${RegExp.escape(kw)}(?![A-Z0-9])',
            caseSensitive: false,
          ))
      .toList();

  /// Keywords that mark the printed grand total (checked before noise removal).
  static const List<String> _totalKeywords = [
    'GRAND TOTAL', 'TOTAL AMOUNT', 'AMOUNT DUE', 'TOTAL DUE', 'TOTAL',
  ];

  /// Parses [rawText] (the full OCR dump, newline separated) into line items.
  ParsedReceipt parse(String rawText) {
    if (rawText.trim().isEmpty) return ParsedReceipt.empty;

    final rawLines = rawText
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (rawLines.isEmpty) return ParsedReceipt.empty;

    final merged = _mergeWrappedLines(rawLines);

    final supplier = _detectSupplier(merged);
    final printedTotal = _detectPrintedTotal(merged);

    final items = <ReceiptLine>[];
    final ignored = <String>[];

    for (var i = 0; i < merged.length; i++) {
      final line = merged[i];
      if (_isNoise(line)) {
        ignored.add(line);
        continue;
      }
      final parsed = _parseLine(line, i + 1);
      if (parsed == null) {
        ignored.add(line);
      } else {
        items.add(parsed);
      }
    }

    return ParsedReceipt(
      lines: items,
      supplier: supplier,
      printedTotal: printedTotal,
      ignoredLines: ignored,
    );
  }

  // ── line assembly ──────────────────────────────────────────────────────

  /// Receipts often wrap one item across two printed lines: the name on one,
  /// the numbers on the next. Joins those back together so the parser sees a
  /// single line.
  ///
  ///   LUCKY ME PANCIT CANTON
  ///       10    8.50    85.00
  List<String> _mergeWrappedLines(List<String> lines) {
    final out = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final current = lines[i];
      final hasMoney = _money.hasMatch(current);
      // The first printed line is the shop header, never a wrapped product
      // name — merging it would turn the supplier into a catalog item.
      final isNameOnly =
          i > 0 && !hasMoney && _letterCount(current) >= 3;

      if (isNameOnly && i + 1 < lines.length) {
        final next = lines[i + 1];
        // Next line is "numbers only" — at most two stray letters, which
        // covers VAT flags printed after the amount (e.g. "85.00 V").
        if (_money.hasMatch(next) && _letterCount(next) <= 2) {
          out.add('$current $next');
          i++; // consume the numeric line
          continue;
        }
      }
      out.add(current);
    }
    return out;
  }

  // ── classification ─────────────────────────────────────────────────────

  bool _isNoise(String line) {
    for (final pattern in _noisePatterns) {
      if (pattern.hasMatch(line)) return true;
    }
    // A line with no letters at all is a divider or a running number.
    if (_letterCount(line) < 2) return true;
    return false;
  }

  String? _detectSupplier(List<String> lines) {
    // The shop name is printed first, before any money appears.
    for (final line in lines.take(5)) {
      if (_money.hasMatch(line)) break;
      final letters = _letterCount(line);
      if (letters >= 4 && line.length <= 60) {
        return _tidy(line);
      }
    }
    return null;
  }

  double? _detectPrintedTotal(List<String> lines) {
    // Scan bottom-up: the grand total is near the end, and scanning upward
    // avoids picking up a "TOTAL" column header from the top of the receipt.
    for (final line in lines.reversed) {
      final upper = line.toUpperCase();
      if (upper.contains('SUBTOTAL') ||
          upper.contains('SUB-TOTAL') ||
          upper.contains('SUB TOTAL')) {
        continue;
      }
      final isTotalLine = _totalKeywords.any(upper.contains);
      if (!isTotalLine) continue;
      final matches = _money.allMatches(line).toList();
      if (matches.isEmpty) continue;
      return _moneyValue(matches.last);
    }
    return null;
  }

  // ── the per-line parse ─────────────────────────────────────────────────

  ReceiptLine? _parseLine(String line, int lineNumber) {
    final matches = _money.allMatches(line).toList();
    if (matches.isEmpty) return null;

    // The last money token on the line is the amount charged for it.
    final amount = _moneyValue(matches.last);
    if (amount <= 0) return null;

    // Text before the first money token holds the name and, usually, the qty.
    var head = line.substring(0, matches.first.start);
    head = head.replaceFirst(_leadingItemCode, '');

    var quantity = 1;
    var quantityWasPrinted = false;
    double? explicitUnitPrice;

    // Case 1 — an explicit "2 @ 48.00" pair anywhere on the line.
    final atMatch = _qtyAtPrice.firstMatch(line);
    if (atMatch != null) {
      final q = int.tryParse(atMatch.group(1)!);
      final unit = double.tryParse(
        '${atMatch.group(2)!.replaceAll(',', '')}.${atMatch.group(3)!}',
      );
      if (q != null && q > 0 && unit != null && unit > 0) {
        quantity = q;
        explicitUnitPrice = unit;
        quantityWasPrinted = true;
        // Strip the pair out of the name region if it sat there.
        if (atMatch.start < matches.first.start) {
          head = line.substring(0, atMatch.start);
          head = head.replaceFirst(_leadingItemCode, '');
        }
      }
    }

    // Case 2 — three numbers on the line: QTY, UNIT PRICE, AMOUNT.
    if (!quantityWasPrinted && matches.length >= 2) {
      final unitPrice = _moneyValue(matches[matches.length - 2]);
      final trailing = _trailingInt(head);
      if (trailing != null &&
          unitPrice > 0 &&
          _closeEnough(trailing * unitPrice, amount)) {
        quantity = trailing;
        explicitUnitPrice = unitPrice;
        quantityWasPrinted = true;
        head = _stripTrailingInt(head);
      }
    }

    // Case 3 — a bare quantity column before the amount: "PANCIT CANTON 10 85.00".
    // Only accepted for small counts, so that pack sizes baked into a product
    // name ("SARDINES 155") are not mistaken for a quantity.
    if (!quantityWasPrinted) {
      final trailing = _trailingInt(head);
      if (trailing != null &&
          trailing >= 1 &&
          trailing <= 99 &&
          amount / trailing >= 0.25) {
        quantity = trailing;
        quantityWasPrinted = true;
        head = _stripTrailingInt(head);
      }
    }

    // Case 4 — quantity printed first: "2 COKE 1.5L 96.00".
    if (!quantityWasPrinted) {
      final leading = RegExp(r'^\s*(\d{1,3})\s+(?=\D)').firstMatch(head);
      if (leading != null) {
        final q = int.tryParse(leading.group(1)!);
        if (q != null && q >= 1 && q <= 99 && amount / q >= 0.25) {
          quantity = q;
          quantityWasPrinted = true;
          head = head.substring(leading.end);
        }
      }
    }

    final name = _tidy(head);
    // A product needs a real name; two letters filters out stray marks.
    if (_letterCount(name) < 2) return null;

    final unitCost = explicitUnitPrice ??
        (quantity > 0 ? amount / quantity : amount);

    return ReceiptLine(
      lineNumber: lineNumber,
      rawText: line,
      name: name,
      quantity: quantity,
      lineAmount: _round2(amount),
      unitCost: _round2(unitCost),
      quantityWasPrinted: quantityWasPrinted,
    );
  }

  // ── small helpers ──────────────────────────────────────────────────────

  static double _moneyValue(RegExpMatch m) {
    final whole = m.group(1)!.replaceAll(',', '');
    return double.parse('$whole.${m.group(2)!}');
  }

  static int? _trailingInt(String head) {
    final m = RegExp(r'(?:^|\s)(\d{1,4})\s*$').firstMatch(head);
    if (m == null) return null;
    return int.tryParse(m.group(1)!);
  }

  static String _stripTrailingInt(String head) =>
      head.replaceFirst(RegExp(r'(?:^|\s)\d{1,4}\s*$'), '');

  static int _letterCount(String s) =>
      RegExp(r'[A-Za-z]').allMatches(s).length;

  /// Allows a peso of slack so VAT rounding on the receipt does not reject
  /// an otherwise correct qty x price = amount reading.
  static bool _closeEnough(double a, double b) => (a - b).abs() <= 1.0;

  static double _round2(double v) => (v * 100).round() / 100;

  /// Cleans separators and stray punctuation off a product name.
  static String _tidy(String s) {
    var out = s.replaceAll(RegExp(r'[\.\-_*]{2,}'), ' ');
    out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
    out = out.replaceAll(RegExp(r'^[^A-Za-z0-9]+'), '');
    out = out.replaceAll(RegExp(r'[^A-Za-z0-9\)\]]+$'), '');
    return out.trim();
  }
}
