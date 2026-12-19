// lib/features/import/models/import_row.dart
import 'package:equatable/equatable.dart';

/// What importing one spreadsheet row would do to the catalog.
enum ImportStatus {
  /// No product with this name exists yet — it will be created.
  newProduct,

  /// Name matches an existing product whose price and/or cost differ.
  update,

  /// Name matches an existing product and nothing would change.
  unchanged,

  /// The row cannot be imported. [ImportRow.message] says why.
  error,
}

/// A single parsed spreadsheet row, plus what the app decided about it.
class ImportRow extends Equatable {
  /// 1-based row number in the source file, so the owner can find and fix it.
  final int rowNumber;

  final String name;
  final double? price;
  final double? cost;

  /// Null when the file did not supply a unit for this row.
  ///
  /// Nullable on purpose: importing a Name+Price sheet to correct prices must
  /// not quietly reset every matched product's unit to the default. Defaults
  /// are applied only when creating a product, never when updating one.
  final String? unit;

  /// Null when the file did not supply a category. Same reasoning as [unit].
  final String? category;

  final String? barcode;

  final ImportStatus status;

  /// Why the row errored, or what will change. Shown in the preview table.
  final String? message;

  /// Firestore id of the matched product, when [status] is update/unchanged.
  final String? matchedId;

  /// The catalog's current price, for the "₱48 → ₱52" preview.
  final double? currentPrice;
  final double? currentCost;

  /// Whether the owner has this row ticked to apply. Error rows are never
  /// selectable.
  final bool selected;

  const ImportRow({
    required this.rowNumber,
    required this.name,
    required this.price,
    required this.cost,
    required this.unit,
    required this.category,
    required this.barcode,
    required this.status,
    this.message,
    this.matchedId,
    this.currentPrice,
    this.currentCost,
    this.selected = true,
  });

  bool get isApplicable =>
      status == ImportStatus.newProduct || status == ImportStatus.update;

  ImportRow copyWith({
    ImportStatus? status,
    String? message,
    String? matchedId,
    double? currentPrice,
    double? currentCost,
    bool? selected,
  }) =>
      ImportRow(
        rowNumber: rowNumber,
        name: name,
        price: price,
        cost: cost,
        unit: unit,
        category: category,
        barcode: barcode,
        status: status ?? this.status,
        message: message ?? this.message,
        matchedId: matchedId ?? this.matchedId,
        currentPrice: currentPrice ?? this.currentPrice,
        currentCost: currentCost ?? this.currentCost,
        selected: selected ?? this.selected,
      );

  @override
  List<Object?> get props =>
      [rowNumber, name, price, cost, unit, category, barcode, status,
       matchedId, selected];
}

final RegExp _letterAboveAscii = RegExp(r'\p{L}', unicode: true);

/// A product name with case, spacing and punctuation removed, so that
/// "Coke 1.5L", "coke 1.5 L" and "COKE-1.5L" all compare equal.
///
/// A decimal point between two digits is kept: "1.5L" and "15L" are
/// different products and must not collide.
String looseNameKey(String name) {
  final s = name.toLowerCase();
  final out = StringBuffer();
  bool isDigit(int i) =>
      i >= 0 && i < s.length && s.codeUnitAt(i) >= 48 && s.codeUnitAt(i) <= 57;
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    // Above ASCII, keep letters such as "ñ" but drop spaces and symbols
    // (non-breaking spaces, "₱", dashes, bullets) that Notes apps paste.
    final alnum = (c >= 48 && c <= 57) ||
        (c >= 97 && c <= 122) ||
        (c > 127 && _letterAboveAscii.hasMatch(String.fromCharCode(c)));
    if (alnum) {
      out.writeCharCode(c);
    } else if ((c == 46 || c == 44) && isDigit(i - 1) && isDigit(i + 1)) {
      out.write('.');
    }
  }
  return out.toString();
}

/// The result of parsing a whole file, before reconciliation.
class ParsedSheet extends Equatable {
  final List<ImportRow> rows;

  /// Column headings the parser recognised, for the "we read your file as…"
  /// hint on the preview screen.
  final Map<String, String> detectedColumns;

  /// Set when the file could not be read at all.
  final String? fatalError;

  const ParsedSheet({
    required this.rows,
    this.detectedColumns = const {},
    this.fatalError,
  });

  const ParsedSheet.failed(String error)
      : rows = const [],
        detectedColumns = const {},
        fatalError = error;

  @override
  List<Object?> get props => [rows, detectedColumns, fatalError];
}
