import 'dart:typed_data';

/// Non-web fallback. Browser downloads are a web-only concept, so on other
/// platforms the caller should fall back to sharing/printing instead.
///
/// Returns false to signal "not handled here".
Future<bool> downloadBytes(
  Uint8List bytes,
  String filename,
  String mimeType,
) async {
  return false;
}
