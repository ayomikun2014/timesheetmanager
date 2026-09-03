import 'package:flutter/material.dart';

import '../../../core/services/storage_service.dart';
import '../../../core/theme/app_theme.dart';

/// Uploads one company image (logo, signature or stamp) to Firebase Storage
/// and previews the current one.
///
/// Owns the upload itself so the settings screen only deals in the resulting
/// URL and path; the caller persists those with the rest of the profile.
class CompanyImagePicker extends StatefulWidget {
  final String label;
  final String helper;

  /// Storage folder — must be one of the folders allowed by storage.rules.
  final String folder;

  final String currentUrl;
  final String currentPath;

  /// Called with the new URL and path after a successful upload, or with two
  /// empty strings when the image is removed.
  final void Function(String url, String path) onChanged;

  /// Signatures and stamps are wider than they are tall; a logo is squarer.
  final double previewHeight;

  const CompanyImagePicker({
    super.key,
    required this.label,
    required this.helper,
    required this.folder,
    required this.currentUrl,
    required this.currentPath,
    required this.onChanged,
    this.previewHeight = 72,
  });

  @override
  State<CompanyImagePicker> createState() => _CompanyImagePickerState();
}

class _CompanyImagePickerState extends State<CompanyImagePicker> {
  final _storage = StorageService();
  bool _busy = false;
  String? _error;

  Future<void> _pickAndUpload() async {
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final file = await _storage.pickImage();
      if (file == null) {
        // Cancelled — leave the existing image alone.
        if (mounted) setState(() => _busy = false);
        return;
      }

      final uploaded = await _storage.uploadImage(
        file: file,
        folder: widget.folder,
      );

      // Remove the file this one replaces, so the bucket doesn't accumulate
      // every logo the company has ever used.
      final previous = widget.currentPath;
      if (previous.isNotEmpty && previous != uploaded.path) {
        await _storage.deleteImage(previous);
      }

      if (!mounted) return;
      widget.onChanged(uploaded.url, uploaded.path);
      setState(() => _busy = false);
    } on StorageFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Upload failed: $e';
      });
    }
  }

  Future<void> _remove() async {
    final path = widget.currentPath;
    widget.onChanged('', '');
    if (path.isNotEmpty) await _storage.deleteImage(path);
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = widget.currentUrl.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12.5,
            color: AppTheme.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppTheme.surfaceAlt,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _error != null ? AppTheme.danger : AppTheme.cardBorder,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: widget.previewHeight,
                child: Center(
                  child: hasImage
                      ? Image.network(
                          widget.currentUrl,
                          height: widget.previewHeight,
                          fit: BoxFit.contain,
                          // A broken link shouldn't render as a crash box.
                          errorBuilder: (_, _, _) => const Text(
                            'Preview unavailable',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        )
                      : Text(
                          'No image uploaded',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textMuted,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else ...[
                    TextButton.icon(
                      onPressed: _pickAndUpload,
                      icon: const Icon(Icons.upload_rounded, size: 16),
                      label: Text(hasImage ? 'Replace' : 'Upload'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    if (hasImage)
                      TextButton.icon(
                        onPressed: _remove,
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 16,
                        ),
                        label: const Text('Remove'),
                        style: TextButton.styleFrom(
                          foregroundColor: AppTheme.danger,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ],
              ),
              Text(
                _error ?? widget.helper,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.3,
                  color: _error != null ? AppTheme.danger : AppTheme.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
