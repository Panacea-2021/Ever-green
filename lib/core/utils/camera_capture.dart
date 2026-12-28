import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';

import 'camera_capture_stub.dart'
    if (dart.library.js_interop) 'camera_capture_web.dart' as implementation;

/// Web only: opens a live webcam preview and returns the captured photo, or
/// null if the user cancelled. Throws if the camera is unavailable or the
/// permission was denied. (On mobile, `ImagePicker` opens the camera itself.)
Future<XFile?> captureWebPhoto(BuildContext context) =>
    implementation.captureWebPhoto(context);
