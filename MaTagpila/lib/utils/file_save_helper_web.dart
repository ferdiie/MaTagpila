// lib/utils/file_save_helper_web.dart
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class FileSaveHelper {
  /// Triggers a browser download. Returns null — there is no local path.
  static Future<String?> save(
    Uint8List bytes,
    String filename, {
    String mimeType = 'application/octet-stream',
  }) async {
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: mimeType),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
    anchor.href = url;
    anchor.setAttribute('download', filename);
    anchor.click();
    web.URL.revokeObjectURL(url);
    return null;
  }

  /// Already downloaded by the browser — nothing to open.
  static Future<void> open(String path) async {}
}
