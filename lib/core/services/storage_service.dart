import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';

/// An image that has been uploaded to Firebase Storage.
///
/// Both halves are kept: the [url] renders in `Image.network`, while the
/// [path] is what lets us re-download the raw bytes through the SDK and
/// delete the old file when it is replaced.
class UploadedImage {
  final String url;
  final String path;

  const UploadedImage({required this.url, required this.path});
}

/// Thrown for problems worth showing the user verbatim.
class StorageFailure implements Exception {
  final String message;
  const StorageFailure(this.message);

  @override
  String toString() => message;
}

/// Picks and stores the company's images (logo, signature, stamp).
///
/// Images live in Firebase Storage rather than inside the Firestore document
/// because a base64 logo would eat into the 1 MB document limit that the rest
/// of the company profile shares.
class StorageService {
  static const int maxBytes = 2 * 1024 * 1024; // 2 MB

  static const List<String> allowedExtensions = ['png', 'jpg', 'jpeg', 'webp'];

  FirebaseStorage get _storage => FirebaseStorage.instance;

  /// Opens the browser file dialog and returns the chosen image, or null if
  /// the user cancelled.
  ///
  /// `withData: true` is required on web — there is no file system path to
  /// read from afterwards, so the bytes must come back with the selection.
  Future<PlatformFile?> pickImage() async {
    // file_picker 11 exposes pickFiles as a static; the older
    // `FilePicker.platform` accessor was dropped.
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
      withData: true,
      allowMultiple: false,
    );

    final file = result?.files.singleOrNull;
    if (file == null) return null;

    if (file.bytes == null) {
      throw const StorageFailure('Could not read that file. Please try again.');
    }
    if (file.bytes!.lengthInBytes > maxBytes) {
      throw const StorageFailure(
        'That image is larger than 2 MB. Please choose a smaller file.',
      );
    }
    return file;
  }

  /// Uploads [file] under [folder] and returns its URL and storage path.
  ///
  /// The name is timestamped so replacing an image never collides with a
  /// cached copy of the previous one at the same URL.
  Future<UploadedImage> uploadImage({
    required PlatformFile file,
    required String folder,
  }) async {
    final bytes = file.bytes;
    if (bytes == null) {
      throw const StorageFailure('Could not read that file. Please try again.');
    }

    final extension = (file.extension ?? 'png').toLowerCase();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final path = (folder == 'avatars' || folder.startsWith('avatars/'))
        ? 'avatars/$stamp.$extension'
        : 'company/$folder/$stamp.$extension';

    try {
      final ref = _storage.ref(path);
      await ref.putData(
        bytes,
        SettableMetadata(
          contentType: _contentTypeFor(extension),
          // Immutable filenames, so let browsers hold on to them.
          cacheControl: 'public, max-age=31536000',
        ),
      );
      return UploadedImage(url: await ref.getDownloadURL(), path: path);
    } on FirebaseException catch (e) {
      throw StorageFailure(_friendlyMessage(e));
    }
  }

  /// Raw bytes for an uploaded image, fetched through the SDK.
  ///
  /// Deliberately not an HTTP GET on the download URL: Storage lives on a
  /// different origin to the app, so a direct fetch is a cross-origin request
  /// that fails unless the bucket has a CORS policy. Going through the SDK
  /// sidesteps that, which matters because this is what feeds images into
  /// generated PDFs.
  Future<Uint8List?> imageBytes(String path) async {
    if (path.trim().isEmpty) return null;
    try {
      return await _storage.ref(path).getData(maxBytes);
    } on FirebaseException {
      // A missing or unreadable image should never take a document down with
      // it — callers fall back to rendering without it.
      return null;
    }
  }

  /// Removes a previously uploaded image. Safe to call for a path that has
  /// already gone.
  Future<void> deleteImage(String path) async {
    if (path.trim().isEmpty) return;
    try {
      await _storage.ref(path).delete();
    } on FirebaseException {
      // Best effort: an orphaned file is not worth failing a profile save.
    }
  }

  static String _contentTypeFor(String extension) => switch (extension) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    _ => 'image/jpeg',
  };

  static String _friendlyMessage(FirebaseException e) => switch (e.code) {
    'unauthorized' =>
      'Upload was refused. Check the Storage security rules allow writes.',
    'canceled' => 'Upload cancelled.',
    'object-not-found' => 'That file no longer exists in storage.',
    'retry-limit-exceeded' =>
      'Upload timed out. Check your connection and try again.',
    _ => 'Upload failed: ${e.message ?? e.code}',
  };
}
