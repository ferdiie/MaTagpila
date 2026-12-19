// lib/utils/file_save_helper_stub.dart
// Stub — satisfies the interface for conditional imports; never called.
import 'dart:typed_data';

abstract class FileSaveHelper {
  static Future<String?> save(
    Uint8List bytes,
    String filename, {
    String mimeType = 'application/octet-stream',
  }) async =>
      null;

  static Future<void> open(String path) async {}
}
