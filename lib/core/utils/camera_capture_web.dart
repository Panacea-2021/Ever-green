import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:web/web.dart' as web;

int _viewCounter = 0;

/// Opens the browser webcam (getUserMedia) in a dialog with a live preview and
/// a Capture button. Returns the captured JPEG, or null if cancelled.
Future<XFile?> captureWebPhoto(BuildContext context) async {
  final web.MediaStream stream;
  try {
    stream = await web.window.navigator.mediaDevices
        .getUserMedia(web.MediaStreamConstraints(video: true.toJS))
        .toDart;
  } catch (_) {
    throw Exception(
      'Camera not available. Allow camera access in the browser and try again.',
    );
  }

  void stopCamera() {
    for (final track in stream.getTracks().toDart) {
      track.stop();
    }
  }

  final video = web.HTMLVideoElement()
    ..autoplay = true
    ..muted = true
    ..playsInline = true
    ..srcObject = stream;
  video.style
    ..width = '100%'
    ..height = '100%'
    ..objectFit = 'cover'
    ..backgroundColor = '#000';

  final viewType = 'evergreen-webcam-${_viewCounter++}';
  ui_web.platformViewRegistry.registerViewFactory(viewType, (int _) => video);

  if (!context.mounted) {
    stopCamera();
    return null;
  }

  try {
    return await showDialog<XFile?>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Take Photo'),
        content: SizedBox(
          width: 480,
          height: 360,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: HtmlElementView(viewType: viewType),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.camera_alt),
            label: const Text('Capture'),
            onPressed: () {
              final width = video.videoWidth;
              final height = video.videoHeight;
              if (width == 0 || height == 0) return; // camera not ready yet
              final canvas = web.HTMLCanvasElement()
                ..width = width
                ..height = height;
              final context2d =
                  canvas.getContext('2d')! as web.CanvasRenderingContext2D;
              context2d.drawImage(video, 0, 0);
              final dataUrl = canvas.toDataURL('image/jpeg', 0.85.toJS);
              final bytes = base64Decode(dataUrl.split(',').last);
              final blob = web.Blob(
                [bytes.toJS].toJS,
                web.BlobPropertyBag(type: 'image/jpeg'),
              );
              Navigator.pop(
                ctx,
                XFile.fromData(
                  bytes,
                  mimeType: 'image/jpeg',
                  name: 'profile_photo.jpg',
                  path: web.URL.createObjectURL(blob),
                ),
              );
            },
          ),
        ],
      ),
    );
  } finally {
    stopCamera();
  }
}
