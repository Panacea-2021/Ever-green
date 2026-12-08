import 'dart:typed_data';

import 'file_download_stub.dart'
    if (dart.library.js_interop) 'file_download_web.dart'
    if (dart.library.io) 'file_download_io.dart' as implementation;

/// Saves [bytes] as [filename] via a browser download (web) or a save dialog
/// (desktop/mobile).
Future<void> downloadBytes(
  Uint8List bytes,
  String filename, {
  String mimeType = 'application/octet-stream',
}) =>
    implementation.downloadBytes(bytes, filename, mimeType: mimeType);
