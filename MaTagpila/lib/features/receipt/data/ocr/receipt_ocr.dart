// lib/features/receipt/data/ocr/receipt_ocr.dart
//
// Conditional export, mirroring lib/utils/pdf_save_helper.dart.
//
// google_mlkit_text_recognition pulls in dart:io and only ships Android and
// iOS implementations, so importing it from a web build breaks compilation.
// Web therefore gets the stub, which reports the feature as unsupported;
// the Receipt Scanner entry point is hidden there.
//
//   • Flutter Web     → receipt_ocr_stub.dart    (unsupported)
//   • Android / iOS   → receipt_ocr_mlkit.dart   (on-device ML Kit)
//
export 'receipt_ocr_stub.dart'
    if (dart.library.io) 'receipt_ocr_mlkit.dart';
