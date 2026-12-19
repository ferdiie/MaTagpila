// lib/utils/file_save_helper_mobile.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';

class FileSaveHelper {
  /// Writes to the platform's Downloads folder where one exists, falling back
  /// to the app documents directory. Returns the saved path.
  static Future<String?> save(
    Uint8List bytes,
    String filename, {
    String mimeType = 'application/octet-stream',
  }) async {
    Directory? dir;

    if (Platform.isAndroid) {
      dir = Directory('/storage/emulated/0/Download');
      if (!await dir.exists()) {
        dir = await getApplicationDocumentsDirectory();
      }
    } else if (Platform.isIOS) {
      dir = await getApplicationDocumentsDirectory();
    } else {
      final home = Platform.environment['USERPROFILE'] ??
          Platform.environment['HOME'];
      if (home != null) {
        dir = Directory('$home/Downloads');
        if (!await dir.exists()) {
          dir = await getApplicationDocumentsDirectory();
        }
      } else {
        dir = await getApplicationDocumentsDirectory();
      }
    }

    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes);
    return file.path;
  }

  static Future<void> open(String path) async {
    await OpenFile.open(path);
  }
}
