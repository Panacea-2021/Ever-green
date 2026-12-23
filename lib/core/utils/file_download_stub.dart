import 'dart:typed_data';

Future<void> downloadBytes(
  Uint8List bytes,
  String filename, {
  String mimeType = 'application/octet-stream',
}) async {
  throw UnsupportedError('File download is not available on this platform');
}
