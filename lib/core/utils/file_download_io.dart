import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

Future<void> downloadBytes(
  Uint8List bytes,
  String filename, {
  String mimeType = 'application/octet-stream',
}) async {
  final ext = filename.contains('.')
      ? filename.split('.').last.toLowerCase()
      : 'bin';
  await FilePicker.saveFile(
    dialogTitle: 'Save file',
    fileName: filename,
    type: FileType.custom,
    allowedExtensions: [ext],
    bytes: bytes,
  );
}
