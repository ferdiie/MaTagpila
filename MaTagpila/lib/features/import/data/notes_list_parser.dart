// lib/features/import/data/notes_list_parser.dart
//
// Reads a product list typed in a phone's Notes app and pasted into the app,
// one product per line with the price at the end:
//
//   Drinks:
//   Coke 1.5L - 75
//   Sardinas ₱25.50
//   1. Lucky Me pancit canton 15
//
// Pure Dart (no Firebase or Flutter) so the line rules are unit-testable —
// see test/notes_list_parser_test.dart.
//
// The rules are deliberately forgiving about how a line is written, because
// the people using this are not going to learn a format. Anything the parser
// is unsure about becomes an error row in the preview, never a silent guess.

import '../models/import_row.dart';
import 'spreadsheet_parser.dart';

class NotesListParser {
  /// When true, a line ending in two numbers reads them as cost, then price:
  /// "Coke 1.5L 60 75" → cost 60, price 75. Off by default, because product
  /// names often carry a number of their own ("Lucky Me 555").
  final bool costBeforePrice;

  const NotesListParser({this.costBeforePrice = false});

  /// Informal headings people type above a group of products, mapped onto the
  /// app's categories. Exact category names are matched separately.
  static const Map<String, String> _headingAliases = {
    'drinks': 'Beverages',
    'drink': 'Beverages',
    'inumin': 'Beverages',
    'softdrinks': 'Beverages',
    'soft drinks': 'Beverages',
    'juice': 'Beverages',
    'juices': 'Beverages',
    'alak': 'Alcoholic Drinks',
    'beer': 'Alcoholic Drinks',
    'liquor': 'Alcoholic Drinks',
    'de lata': 'Canned Goods',
    'delata': 'Canned Goods',
    'canned': 'Canned Goods',
    'sitsirya': 'Snacks',
    'chichirya': 'Snacks',
    'chichiria': 'Snacks',
    'snack': 'Snacks',
    'frozen': 'Frozen Goods',
    'yelo': 'Frozen Goods',
    'grocery': 'Food Grocery',
    'groceries': 'Food Grocery',
    'pagkain': 'Food Grocery',
    'food': 'Food Grocery',
    'sachet': 'Powdered Sachets',
    'sachets': 'Powdered Sachets',
    'powdered': 'Powdered Sachets',
    'sigarilyo': 'Cigarettes',
    'yosi': 'Cigarettes',
    'cigarette': 'Cigarettes',
    'sauce': 'Condiments',
    'sauces': 'Condiments',
    'pampalasa': 'Condiments',
    'sabon': 'Household & Personal Care',
    'toiletries': 'Household & Personal Care',
    'household': 'Household & Personal Care',
    'personal care': 'Household & Personal Care',
    'school': 'School Supplies',
    'school supplies': 'School Supplies',
    'others': 'Others',
    'iba pa': 'Others',
    'misc': 'Others',
  };

  /// Bullets, list numbers and checklist boxes that Notes apps put in front
  /// of a line: "- ", "• ", "1. ", "2) ", "☐ ", "- [ ] ".
  static final RegExp _leadingMarker = RegExp(
    r'^(?:[-•*▪●◦·>]+\s*)?(?:\[[ xX]?\]\s*|[☐☑✓✔]\s*)?(?:\d{1,3}[.)]\s+)?',
  );

  /// "₱", "PHP", "pesos", and a "P" written straight before a number.
  static final RegExp _currency = RegExp(
    r'₱|(?<![A-Za-z])(?:php|pesos?)(?![A-Za-z])|(?<![A-Za-z])P(?=\s?\d)',
    caseSensitive: false,
  );

  /// "/pc", "/kg", "each", "ea.", "per pack" after the price.
  static final RegExp _perUnitSuffix = RegExp(
    r'(?:\s*/\s*[A-Za-z]+|(?:^|\s)(?:each|ea\.?|per\s+[A-Za-z]+))\s*$',
    caseSensitive: false,
  );

  /// A number at the very end, standing on its own (not glued to a letter as
  /// in "C2" or "Coke1.5"). Thousands may be written "1,250".
  static final RegExp _trailingNumber = RegExp(
    r'(?:^|(?<=[\s\-–—=:|@]))(\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:[.,]\d{1,2})?|\d+\.\d+)$',
  );

  /// Separators people put between a name and its price.
  static final RegExp _trailingSeparators = RegExp(r'[\s\-–—=:|@,.;]+$');

  ParsedSheet parse(String text) {
    final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

    final rows = <ImportRow>[];
    final seen = <String, int>{};
    String? category;
    var anyContent = false;

    for (var i = 0; i < lines.length; i++) {
      final lineNumber = i + 1;
      var line = lines[i].trim();
      if (line.isEmpty) continue;
      anyContent = true;

      line = line.replaceFirst(_leadingMarker, '').trim();
      if (line.isEmpty) continue;

      // A line with no digits is either a heading or a product whose price
      // was forgotten. Only treat it as a heading when it looks like one, so
      // a forgotten price is reported rather than swallowed.
      if (!RegExp(r'\d').hasMatch(line)) {
        final endsWithColon = line.endsWith(':');
        final heading = line.replaceAll(RegExp(r'[:\s]+$'), '');
        final matched = matchHeading(heading);
        if (endsWithColon || matched != null) {
          // An unrecognised heading ("Bago:") still ends the previous group,
          // so its products don't inherit the wrong category.
          category = matched;
          continue;
        }
        rows.add(_error(lineNumber, line,
            'No price found. Put the price at the end, like "$line 25".'));
        continue;
      }

      rows.add(_parseProductLine(
        line: line,
        lineNumber: lineNumber,
        category: category,
        seen: seen,
      ));
    }

    if (!anyContent) {
      return const ParsedSheet.failed('Paste your list first.');
    }
    if (rows.isEmpty) {
      return const ParsedSheet.failed(
        'No products found. Write one product per line with its price at '
        'the end, like "Coke 1.5L 75".',
      );
    }
    return ParsedSheet(rows: rows);
  }

  ImportRow _parseProductLine({
    required String line,
    required int lineNumber,
    required String? category,
    required Map<String, int> seen,
  }) {
    final original = line;
    var rest = line
        .replaceAll(_currency, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    rest = rest.replaceFirst(_perUnitSuffix, '');
    rest = rest.replaceFirst(_trailingSeparators, '');

    final priceTaken = _takeTrailingNumber(rest);
    if (priceTaken == null) {
      return _error(lineNumber, original,
          'No price at the end of this line. Write it like "Coke 1.5L 75".');
    }
    final price = priceTaken.value;
    rest = priceTaken.rest;

    double? cost;
    if (costBeforePrice) {
      final costTaken = _takeTrailingNumber(rest);
      if (costTaken != null) {
        cost = costTaken.value;
        rest = costTaken.rest;
      }
    }

    final name = rest.replaceAll(RegExp(r'\s+'), ' ').trim();

    if (name.isEmpty) {
      return _error(lineNumber, original, 'Missing product name');
    }
    if (name.length > 120) {
      return _error(lineNumber, name, 'Product name is too long');
    }
    // Firestore rules reject a non-positive price on create.
    if (price <= 0) {
      return _error(lineNumber, name, 'Price must be greater than 0');
    }
    if (price > 1000000) {
      return _error(lineNumber, name, 'Price looks too large');
    }

    // Spacing and punctuation are ignored when spotting repeats, so
    // "Coke 1.5L" and "coke 1.5 L" on two lines are one product, not a race
    // over which price wins.
    final key = looseNameKey(name);
    final firstSeen = seen[key];
    if (firstSeen != null) {
      return _error(lineNumber, name, 'Same product as line $firstSeen');
    }
    seen[key] = lineNumber;

    return ImportRow(
      rowNumber: lineNumber,
      name: name,
      price: price,
      cost: cost,
      unit: null,
      category: category,
      barcode: null,
      status: ImportStatus.newProduct,
    );
  }

  /// Splits "Coke 1.5L - 75" into 75 and "Coke 1.5L".
  static ({double value, String rest})? _takeTrailingNumber(String text) {
    final m = _trailingNumber.firstMatch(text);
    if (m == null) return null;
    final value = _parseNumber(m.group(1)!);
    if (value == null) return null;
    final rest = text.substring(0, m.start).replaceFirst(_trailingSeparators, '');
    return (value: value, rest: rest);
  }

  /// "1,250" is a thousand; "12,50" is twelve-fifty.
  static double? _parseNumber(String raw) {
    if (RegExp(r'^\d{1,3}(?:,\d{3})+(?:\.\d+)?$').hasMatch(raw)) {
      return double.tryParse(raw.replaceAll(',', ''));
    }
    return double.tryParse(raw.replaceAll(',', '.'));
  }

  /// The category a heading line names, or null when it names none.
  ///
  /// Null rather than "Others" on purpose: products under an unrecognised
  /// heading keep whatever category they already have when updated.
  static String? matchHeading(String heading) {
    final v = heading
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z& ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (v.isEmpty) return null;
    for (final c in SpreadsheetParser.knownCategories) {
      if (c.toLowerCase() == v) return c;
    }
    return _headingAliases[v];
  }

  static ImportRow _error(int lineNumber, String name, String message) =>
      ImportRow(
        rowNumber: lineNumber,
        name: name,
        price: null,
        cost: null,
        unit: null,
        category: null,
        barcode: null,
        status: ImportStatus.error,
        message: message,
        selected: false,
      );
}
