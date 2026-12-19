// lib/features/receipt/data/ocr/receipt_ocr_stub.dart
//
// Web (and any platform without dart:io). On-device text recognition is not
// available, so the scanner is hidden rather than failing at runtime.

class ReceiptOcr {
  const ReceiptOcr();

  /// False on web — callers hide the Receipt Scanner entry point.
  static bool get isSupported => false;

  /// Why the scanner is unavailable, shown to the owner if they reach it.
  static String get unsupportedReason =>
      'Receipt scanning needs the phone camera and on-device text '
      'recognition, which are only available in the Android and iOS app. '
      'Open Ma.Tagpila on your phone to scan receipts.';

  Future<String> extractText(String imagePath) async {
    throw UnsupportedError(unsupportedReason);
  }
}
