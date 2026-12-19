// lib/features/receipt/models/receipt_line.dart
import 'package:equatable/equatable.dart';

/// One purchased item read off a supplier receipt.
///
/// [lineAmount] is the peso total printed for the line; [unitCost] is what a
/// single piece cost, which is what the catalog compares against.
class ReceiptLine extends Equatable {
  /// 1-based position of the source line in the OCR text, for the review UI.
  final int lineNumber;

  /// The untouched OCR text, shown beside the parsed values so the owner can
  /// see exactly what the parser worked from.
  final String rawText;

  final String name;
  final int quantity;
  final double lineAmount;
  final double unitCost;

  /// True when the quantity was printed on the receipt rather than assumed.
  final bool quantityWasPrinted;

  const ReceiptLine({
    required this.lineNumber,
    required this.rawText,
    required this.name,
    required this.quantity,
    required this.lineAmount,
    required this.unitCost,
    required this.quantityWasPrinted,
  });

  @override
  List<Object?> get props =>
      [lineNumber, name, quantity, lineAmount, unitCost, quantityWasPrinted];

  @override
  String toString() =>
      'ReceiptLine($name x$quantity @ $unitCost = $lineAmount)';
}

/// Everything the parser could pull out of one receipt photo.
class ParsedReceipt extends Equatable {
  final List<ReceiptLine> lines;

  /// Best guess at the store the goods were bought from (usually the first
  /// printed line). Saved on the scan record so the owner can tell receipts
  /// apart later.
  final String? supplier;

  /// The TOTAL printed on the receipt, when one was found. Compared against
  /// the sum of the parsed lines to warn about missed or misread lines.
  final double? printedTotal;

  /// Lines the parser deliberately skipped (headers, VAT, change, …).
  final List<String> ignoredLines;

  const ParsedReceipt({
    required this.lines,
    this.supplier,
    this.printedTotal,
    this.ignoredLines = const [],
  });

  static const empty = ParsedReceipt(lines: []);

  double get parsedTotal =>
      lines.fold<double>(0, (sum, l) => sum + l.lineAmount);

  /// True when a total was printed and the parsed lines add up to it
  /// (within one peso, to absorb rounding and VAT lines).
  bool get totalsAgree {
    final printed = printedTotal;
    if (printed == null) return true;
    return (printed - parsedTotal).abs() <= 1.0;
  }

  @override
  List<Object?> get props => [lines, supplier, printedTotal];
}
