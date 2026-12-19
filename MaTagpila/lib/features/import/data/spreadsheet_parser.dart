// lib/features/import/data/spreadsheet_parser.dart
//
// Reads an .xlsx / .xls / .csv file into ImportRows.
//
// Pure Dart (excel + csv only, no Firebase or Flutter) so the column
// detection and validation rules are unit-testable — see
// test/spreadsheet_parser_test.dart.
//
// Column order is not fixed. Owners export from all sorts of places, so the
// parser finds the header row and maps headings by keyword, accepting both
// English and common Filipino terms.

import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart';

import '../models/import_row.dart';

class SpreadsheetParser {
  const SpreadsheetParser();

  /// Headings accepted for each field, lower-cased and punctuation-stripped.
  /// Order matters: the first keyword that a heading *contains* wins, so more
  /// specific terms are listed before looser ones.
  static const Map<String, List<String>> _columnKeywords = {
    'cost': [
      'unit cost', 'unitcost', 'buying price', 'purchase price',
      'wholesale', 'supplier price', 'capital', 'puhunan', 'cost',
    ],
    'price': [
      'selling price', 'sellingprice', 'retail price', 'srp',
      'price', 'presyo', 'halaga', 'amount',
    ],
    'name': [
      'product name', 'item name', 'description', 'product', 'item',
      'name', 'pangalan', 'produkto',
    ],
    'unit': ['unit', 'uom', 'measure', 'yunit'],
    'category': ['category', 'categ', 'type', 'kategorya'],
    'barcode': ['barcode', 'bar code', 'sku', 'upc', 'code'],
  };

  static const List<String> _validUnits = [
    'pc', 'kg', 'g', 'L', 'mL', 'pack', 'bottle', 'box', 'sachet',
  ];

  /// The category list in add_item_screen.dart.
  static const List<String> knownCategories = [
    'Food Grocery', 'Frozen Goods', 'Canned Goods', 'Powdered Sachets',
    'Snacks', 'Alcoholic Drinks', 'Beverages', 'School Supplies',
    'Household & Personal Care', 'Condiments', 'Cigarettes', 'Others',
  ];

  static const String defaultUnit = 'pc';
  static const String defaultCategory = 'Others';

  /// Entry point. [filename] only decides which reader to use.
  ParsedSheet parse({required Uint8List bytes, required String filename}) {
    final lower = filename.toLowerCase();
    try {
      final table = lower.endsWith('.csv')
          ? _readCsv(bytes)
          : _readExcel(bytes);

      if (table == null || table.isEmpty) {
        return const ParsedSheet.failed(
          'That file has no readable rows. Check that the first sheet has '
          'your products in it.',
        );
      }
      return _rowsFromTable(table);
    } on _SheetException catch (e) {
      return ParsedSheet.failed(e.message);
    } catch (e) {
      return ParsedSheet.failed('Could not read that file: $e');
    }
  }

  // ── file readers ───────────────────────────────────────────────────────

  List<List<String>>? _readCsv(Uint8List bytes) {
    // Excel on Windows often saves CSV as Latin-1; allowMalformed keeps a
    // stray byte from throwing away the whole file.
    final text = utf8.decode(bytes, allowMalformed: true);
    final rows = const CsvToListConverter(
      shouldParseNumbers: false,
      eol: '\n',
    ).convert(text.replaceAll('\r\n', '\n'));
    return rows
        .map((r) => r.map((c) => (c ?? '').toString().trim()).toList())
        .toList();
  }

  List<List<String>>? _readExcel(Uint8List bytes) {
    final Excel book;
    try {
      book = Excel.decodeBytes(bytes);
    } catch (_) {
      throw const _SheetException(
        'That does not look like a valid Excel file. Save it as .xlsx and '
        'try again.',
      );
    }

    if (book.tables.isEmpty) {
      throw const _SheetException('That workbook has no sheets.');
    }

    // Prefer the sheet the file opens on; fall back to the first one.
    final sheetName = book.getDefaultSheet() ?? book.tables.keys.first;
    final sheet = book.tables[sheetName] ?? book.tables.values.first;

    return sheet.rows
        .map((row) => row.map((cell) => _cellToString(cell?.value)).toList())
        .toList();
  }

  /// excel 4.x returns typed CellValues; normalise them all to trimmed text
  /// and let the field parsers decide what the text means.
  static String _cellToString(CellValue? value) {
    if (value == null) return '';
    if (value is TextCellValue) return value.value.toString().trim();
    if (value is IntCellValue) return value.value.toString();
    if (value is DoubleCellValue) {
      final d = value.value;
      // 48.0 should read as "48", not "48.0", so it round-trips cleanly.
      return d == d.roundToDouble() && d.abs() < 1e15
          ? d.toInt().toString()
          : d.toString();
    }
    if (value is BoolCellValue) return value.value.toString();
    if (value is DateCellValue) return value.toString();
    return value.toString().trim();
  }

  // ── header detection and row building ──────────────────────────────────

  ParsedSheet _rowsFromTable(List<List<String>> table) {
    final headerIndex = _findHeaderRow(table);
    if (headerIndex == null) {
      return const ParsedSheet.failed(
        'Could not find a header row. The sheet needs a row of column titles '
        'that includes at least "Name" and "Price".',
      );
    }

    final header = table[headerIndex];
    final mapping = _mapColumns(header);

    if (!mapping.containsKey('name')) {
      return const ParsedSheet.failed(
        'No product-name column found. Add a column titled "Name" '
        '(or "Product", "Item", "Description").',
      );
    }
    if (!mapping.containsKey('price')) {
      return const ParsedSheet.failed(
        'No price column found. Add a column titled "Price" '
        '(or "Selling Price", "SRP").',
      );
    }

    final detected = <String, String>{};
    mapping.forEach((field, col) {
      detected[field] = header[col].trim();
    });

    final rows = <ImportRow>[];
    final seenNames = <String, int>{};

    for (var i = headerIndex + 1; i < table.length; i++) {
      final raw = table[i];
      // Spreadsheet row numbers are 1-based and the user sees them that way.
      final rowNumber = i + 1;

      if (raw.every((c) => c.trim().isEmpty)) continue;

      final row = _buildRow(
        raw: raw,
        mapping: mapping,
        rowNumber: rowNumber,
        seenNames: seenNames,
      );
      rows.add(row);
    }

    if (rows.isEmpty) {
      return ParsedSheet(
        rows: const [],
        detectedColumns: detected,
        fatalError: 'The file has headings but no product rows under them.',
      );
    }

    return ParsedSheet(rows: rows, detectedColumns: detected);
  }

  /// Finds the first row that names both a product and a price column.
  /// Scans the top 20 rows so title/logo banners above the table are skipped.
  int? _findHeaderRow(List<List<String>> table) {
    final limit = table.length < 20 ? table.length : 20;
    for (var i = 0; i < limit; i++) {
      final mapping = _mapColumns(table[i]);
      if (mapping.containsKey('name') && mapping.containsKey('price')) {
        return i;
      }
    }
    return null;
  }

  /// Maps field name → column index, by matching heading keywords.
  Map<String, int> _mapColumns(List<String> header) {
    final result = <String, int>{};
    final taken = <int>{};
    final normalised = header.map(_normaliseHeading).toList();

    // 'cost' is resolved before 'price' so a "Buying Price" column is not
    // swallowed by the looser 'price' keyword. Within a field, keywords are
    // tried most-specific first and a column is only claimed once.
    for (final field in ['cost', 'price', 'name', 'unit', 'category', 'barcode']) {
      final keywords = _columnKeywords[field]!;
      var matched = false;
      for (final keyword in keywords) {
        for (var col = 0; col < normalised.length; col++) {
          if (taken.contains(col)) continue;
          final heading = normalised[col];
          if (heading.isEmpty || !heading.contains(keyword)) continue;
          result[field] = col;
          taken.add(col);
          matched = true;
          break;
        }
        if (matched) break;
      }
    }
    return result;
  }

  static String _normaliseHeading(String h) => h
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  ImportRow _buildRow({
    required List<String> raw,
    required Map<String, int> mapping,
    required int rowNumber,
    required Map<String, int> seenNames,
  }) {
    String cell(String field) {
      final idx = mapping[field];
      if (idx == null || idx >= raw.length) return '';
      return raw[idx].trim();
    }

    final name = cell('name');
    final priceText = cell('price');
    final costText = cell('cost');

    ImportRow error(String message) => ImportRow(
          rowNumber: rowNumber,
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

    if (name.isEmpty) return error('Missing product name');
    if (name.length > 120) return error('Product name is too long');

    final price = _parseMoney(priceText);
    if (priceText.isEmpty) return error('Missing price');
    if (price == null) return error('Price "$priceText" is not a number');
    // Firestore rules reject a non-positive price on create.
    if (price <= 0) return error('Price must be greater than 0');
    if (price > 1000000) return error('Price looks too large');

    double? cost;
    if (costText.isNotEmpty) {
      cost = _parseMoney(costText);
      if (cost == null) return error('Cost "$costText" is not a number');
      if (cost < 0) return error('Cost cannot be negative');
    }

    // A name repeated inside one file would make the second write silently
    // win, so the later row is flagged instead.
    final key = name.toLowerCase().trim();
    final firstSeen = seenNames[key];
    if (firstSeen != null) {
      return error('Duplicate of row $firstSeen in this file');
    }
    seenNames[key] = rowNumber;

    return ImportRow(
      rowNumber: rowNumber,
      name: name,
      price: price,
      cost: cost,
      // Left null when the column is absent or the cell is blank, so an
      // update never overwrites a unit the owner set by hand.
      unit: cell('unit').isEmpty ? null : _normaliseUnit(cell('unit')),
      category: cell('category').isEmpty
          ? null
          : _normaliseCategory(cell('category')),
      barcode: cell('barcode').isEmpty ? null : cell('barcode'),
      // Reconciliation against the catalog sets the real status.
      status: ImportStatus.newProduct,
    );
  }

  /// Accepts "48", "48.50", "₱48.50", "1,234.00", "P 48" and "48 php".
  static double? _parseMoney(String text) {
    if (text.trim().isEmpty) return null;
    var cleaned = text
        .replaceAll(RegExp(r'php|pesos?', caseSensitive: false), '')
        .replaceAll(RegExp(r'[₱P\s]'), '')
        .replaceAll(',', '')
        .trim();
    if (cleaned.isEmpty) return null;
    // A value in parentheses is accounting notation for a negative number.
    final negative = cleaned.startsWith('(') && cleaned.endsWith(')');
    if (negative) cleaned = cleaned.substring(1, cleaned.length - 1);
    final value = double.tryParse(cleaned);
    if (value == null) return null;
    return negative ? -value : value;
  }

  /// Snaps free text onto the unit list the Add Item form uses, so imported
  /// products stay consistent with hand-entered ones.
  static String _normaliseUnit(String raw) {
    if (raw.trim().isEmpty) return defaultUnit;
    final v = raw.trim().toLowerCase();
    for (final unit in _validUnits) {
      if (unit.toLowerCase() == v) return unit;
    }
    const aliases = {
      'piece': 'pc', 'pieces': 'pc', 'pcs': 'pc', 'each': 'pc',
      'kilo': 'kg', 'kilos': 'kg', 'kilogram': 'kg', 'kilograms': 'kg',
      'gram': 'g', 'grams': 'g', 'gm': 'g',
      'liter': 'L', 'litre': 'L', 'liters': 'L', 'l': 'L', 'ltr': 'L',
      'ml': 'mL', 'milliliter': 'mL', 'millilitre': 'mL',
      'packs': 'pack', 'pck': 'pack', 'pkt': 'pack',
      'bottles': 'bottle', 'btl': 'bottle',
      'boxes': 'box', 'bx': 'box',
      'sachets': 'sachet', 'sct': 'sachet',
    };
    return aliases[v] ?? defaultUnit;
  }

  /// Matches against the category list in add_item_screen.dart, falling back
  /// to "Others" so an unknown category never blocks an import.
  static String _normaliseCategory(String raw) {
    if (raw.trim().isEmpty) return defaultCategory;
    final v = raw.trim().toLowerCase();
    for (final c in knownCategories) {
      if (c.toLowerCase() == v) return c;
    }
    for (final c in knownCategories) {
      if (c.toLowerCase().contains(v) || v.contains(c.toLowerCase())) return c;
    }
    return defaultCategory;
  }
}

class _SheetException implements Exception {
  final String message;
  const _SheetException(this.message);
}
