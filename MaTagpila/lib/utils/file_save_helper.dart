// lib/utils/file_save_helper.dart
//
// Saves arbitrary bytes with a caller-supplied MIME type.
//
// PdfSaveHelper hardcodes application/pdf, so the Excel template needs its
// own helper rather than a change to the reports path. Same conditional
// export shape.
//
export 'file_save_helper_stub.dart'
    if (dart.library.html) 'file_save_helper_web.dart'
    if (dart.library.io) 'file_save_helper_mobile.dart';
