// lib/features/receipt/data/ocr/receipt_ocr_mlkit.dart
//
// On-device text recognition via Google ML Kit. Free, offline, and the photo
// never leaves the phone — which matters because receipts carry the owner's
// purchase history.

import 'dart:io';
import 'dart:ui' show Rect;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class ReceiptOcr {
  const ReceiptOcr();

  /// ML Kit ships only for Android and iOS. Desktop builds compile (they have
  /// dart:io) but have no plugin behind the channel, so they are excluded here
  /// rather than failing with a MissingPluginException.
  static bool get isSupported => Platform.isAndroid || Platform.isIOS;

  static String get unsupportedReason =>
      'Receipt scanning is only available in the Android and iOS app.';

  /// Reads [imagePath] and returns the receipt text, one printed row per line.
  Future<String> extractText(String imagePath) async {
    if (!isSupported) throw UnsupportedError(unsupportedReason);

    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result =
          await recognizer.processImage(InputImage.fromFilePath(imagePath));
      return _toReadingOrder(result);
    } finally {
      await recognizer.close();
    }
  }

  /// ML Kit returns blocks in no particular order, and on a receipt the
  /// product name and its amount often land in *different* blocks because
  /// they are printed as separate columns. Using `result.text` directly would
  /// hand the parser the names and the prices in two detached runs.
  ///
  /// This regroups every recognised line by its vertical position so each
  /// printed row of the receipt comes back as one line of text, columns
  /// joined left to right.
  String _toReadingOrder(RecognizedText result) {
    final lines = <TextLine>[];
    for (final block in result.blocks) {
      lines.addAll(block.lines);
    }
    if (lines.isEmpty) return result.text;

    lines.sort((a, b) => _centerY(a.boundingBox)
        .compareTo(_centerY(b.boundingBox)));

    // Typical glyph height drives how far apart two fragments can sit and
    // still belong to the same printed row.
    final heights = lines.map((l) => l.boundingBox.height).toList()..sort();
    final medianHeight = heights[heights.length ~/ 2];
    final rowTolerance = (medianHeight * 0.6).clamp(4.0, 40.0);

    final rows = <List<TextLine>>[];
    for (final line in lines) {
      if (rows.isEmpty) {
        rows.add([line]);
        continue;
      }
      final currentRow = rows.last;
      final rowY = currentRow
              .map((l) => _centerY(l.boundingBox))
              .reduce((a, b) => a + b) /
          currentRow.length;

      if ((_centerY(line.boundingBox) - rowY).abs() <= rowTolerance) {
        currentRow.add(line);
      } else {
        rows.add([line]);
      }
    }

    return rows.map((row) {
      row.sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));
      // Two spaces keeps the column break visible to the parser's regexes.
      return row.map((l) => l.text.trim()).where((t) => t.isNotEmpty).join('  ');
    }).where((l) => l.isNotEmpty).join('\n');
  }

  static double _centerY(Rect r) => r.top + r.height / 2;
}
