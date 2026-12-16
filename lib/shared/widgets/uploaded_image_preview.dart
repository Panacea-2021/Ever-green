import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Displays either a newly picked [file] or an existing [networkUrl] inside a
/// framed thumbnail with a top-right red cross (`×`) remove button.
class RemovableImageThumb extends StatelessWidget {
  const RemovableImageThumb({
    super.key,
    this.file,
    this.networkUrl,
    this.size = 84,
    this.borderColor = const Color(0xFFB9D5BF),
    this.removeButtonKey,
    this.onTap,
    required this.onRemove,
  }) : assert(file != null || networkUrl != null);

  final XFile? file;
  final String? networkUrl;
  final double size;
  final Color borderColor;
  final Key? removeButtonKey;
  final VoidCallback? onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final preview = _buildPreviewImage(file: file, networkUrl: networkUrl, width: size, height: size);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor, width: 1),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: preview,
              ),
            ),
          ),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: Tooltip(
            message: 'Remove image',
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                key: removeButtonKey,
                behavior: HitTestBehavior.opaque,
                onTap: onRemove,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD32F2F),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.18),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.close,
                    size: 13,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shows a popup preview for an uploaded image with a **Remove Image** button.
Future<void> showUploadedImagePreviewDialog(
  BuildContext context, {
  XFile? file,
  String? networkUrl,
  String title = 'Uploaded Image',
  required VoidCallback onRemove,
}) {
  assert(file != null || networkUrl != null);
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF14201A),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: _buildPreviewImage(
                    file: file,
                    networkUrl: networkUrl,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF3A4A3E),
                        side: const BorderSide(color: Color(0xFFDCE5DE)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Close',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('popup-remove-image-button'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        onRemove();
                      },
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text(
                        'Remove Image',
                        style: TextStyle(
                          fontFamily: 'Montserrat',
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFD32F2F),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Shows a compact image-upload dialog matching the Create Company popup
/// (`Choose from Gallery`, `Take Photo`, and optional `Remove Image`).
Future<void> showImageUploadDialog(
  BuildContext context, {
  String title = 'Upload Image',
  required VoidCallback onGallery,
  required VoidCallback onCamera,
  bool hasImage = false,
  String removeLabel = 'Remove Image',
  VoidCallback? onRemove,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Montserrat',
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              _buildPickerActionTile(
                icon: Icons.photo_library,
                label: 'Choose from Gallery',
                iconColor: const Color(0xFF106220),
                surfaceColor: const Color(0xFFF5F8F4),
                iconSurfaceColor: const Color(0xFFE8F5E9),
                onTap: () {
                  Navigator.pop(ctx);
                  onGallery();
                },
              ),
              const SizedBox(height: 12),
              _buildPickerActionTile(
                icon: Icons.camera_alt,
                label: 'Take Photo',
                iconColor: const Color(0xFF106220),
                surfaceColor: const Color(0xFFF5F8F4),
                iconSurfaceColor: const Color(0xFFE8F5E9),
                onTap: () {
                  Navigator.pop(ctx);
                  onCamera();
                },
              ),
              if (hasImage && onRemove != null) ...[
                const SizedBox(height: 12),
                buildRemoveImagePickerTile(
                  label: removeLabel,
                  onTap: () {
                    Navigator.pop(ctx);
                    onRemove();
                  },
                ),
              ],
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _buildPickerActionTile({
  Key? tileKey,
  required IconData icon,
  required String label,
  required Color iconColor,
  required Color surfaceColor,
  required Color iconSurfaceColor,
  Color? labelColor,
  Color? borderColor,
  FontWeight fontWeight = FontWeight.w500,
  required VoidCallback onTap,
}) {
  return InkWell(
    key: tileKey,
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(12),
        border: borderColor == null ? null : Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: iconSurfaceColor,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontWeight: fontWeight,
                color: labelColor,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Red **Remove Image** option row matching the compact image-upload tiles.
Widget buildRemoveImagePickerTile({
  String label = 'Remove Image',
  required VoidCallback onTap,
}) {
  return _buildPickerActionTile(
    tileKey: const ValueKey('picker-remove-image-option'),
    icon: Icons.delete_outline,
    label: label,
    iconColor: const Color(0xFFD32F2F),
    surfaceColor: const Color(0xFFFEF2F2),
    iconSurfaceColor: const Color(0xFFD32F2F).withValues(alpha: 0.12),
    labelColor: const Color(0xFFD32F2F),
    borderColor: const Color(0xFFD32F2F).withValues(alpha: 0.25),
    fontWeight: FontWeight.w600,
    onTap: onTap,
  );
}

Widget _buildPreviewImage({
  XFile? file,
  String? networkUrl,
  double? width,
  double? height,
  BoxFit fit = BoxFit.cover,
}) {
  final fallback = Container(
    width: width ?? 160,
    height: height ?? 160,
    color: Colors.grey.shade200,
    child: Icon(Icons.image, color: Colors.grey.shade400, size: 32),
  );
  if (file != null) {
    return kIsWeb
        ? Image.network(
            file.path,
            width: width,
            height: height,
            fit: fit,
            errorBuilder: (_, __, ___) => fallback,
          )
        : Image.file(
            File(file.path),
            width: width,
            height: height,
            fit: fit,
            errorBuilder: (_, __, ___) => fallback,
          );
  }
  final url = networkUrl?.trim() ?? '';
  if (url.isEmpty) return fallback;
  return Image.network(
    url,
    width: width,
    height: height,
    fit: fit,
    errorBuilder: (_, __, ___) => fallback,
  );
}
