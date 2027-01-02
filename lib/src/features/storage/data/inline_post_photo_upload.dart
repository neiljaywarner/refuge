import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'storage_repository.dart';

final Object _photoDestinationKey = Object();

/// The space that received the current uploaded photo, available while the
/// composer hands that photo to its publish callback.
String? get uploadedPhotoDestination => Zone.current[_photoDestinationKey] as String?;

/// Publishes an uploaded photo with the space captured before the upload.
Future<T> withUploadedPhotoDestination<T>(String space, Future<T> Function() submit) =>
    runZoned(submit, zoneValues: {_photoDestinationKey: space});

/// Raised when an inline photo cannot be uploaded to the media gateway.
///
/// The message is safe to show to the member and never contains image data.
final class InlinePostPhotoUploadException implements Exception {
  const InlinePostPhotoUploadException(this.message);

  final String message;

  @override
  String toString() => 'InlinePostPhotoUploadException: $message';
}

/// True when [imageUrl] is an inline base64 image (`data:image/...;base64,...`).
bool isInlineImageDataUrl(String? imageUrl) {
  final trimmed = imageUrl?.trim() ?? '';
  return trimmed.startsWith('data:image/') && trimmed.contains(';base64,');
}

/// Uploads an inline photo through [storage] and returns the hosted media URL.
///
/// Web posts used to store the photo itself as a data URL. On gateway builds the
/// bytes now go to `POST /api/media/upload` through
/// [StorageRepository.uploadPostMedia], and the post stores the returned URL.
/// Any other URL is returned unchanged. Failures throw
/// [InlinePostPhotoUploadException] so the composer can keep the draft.
Future<String?> uploadInlinePostPhoto({
  required StorageRepository storage,
  required String? imageUrl,
  required String spaceSlug,
  DateTime Function()? clock,
}) async {
  if (!isInlineImageDataUrl(imageUrl)) return imageUrl;
  final trimmed = imageUrl!.trim();
  final comma = trimmed.indexOf(',');
  final header = trimmed.substring(0, comma);
  final Uint8List bytes;
  try {
    bytes = base64Decode(trimmed.substring(comma + 1));
  } on FormatException {
    throw const InlinePostPhotoUploadException(
      'This photo could not be read. Please attach it again.',
    );
  }
  final mime = header.substring('data:'.length, header.indexOf(';'));
  final extension = switch (mime) {
    'image/jpeg' || 'image/jpg' => 'jpg',
    'image/webp' => 'webp',
    'image/gif' => 'gif',
    _ => 'png',
  };
  final safeSlug = spaceSlug.replaceAll(RegExp('[^A-Za-z0-9_-]'), '-');
  final stamp = (clock ?? DateTime.now)().toUtc().microsecondsSinceEpoch;
  try {
    return await storage.uploadPostMedia(
      spaceSlug: safeSlug.isEmpty ? 'general' : safeSlug,
      bytes: bytes,
      filename: 'photo-$stamp.$extension',
    );
  } on Exception catch (error) {
    throw InlinePostPhotoUploadException(_friendlyMessage(error));
  }
}

String _friendlyMessage(Exception error) {
  final text = error.toString();
  if (text.contains('Sign in is required')) {
    return 'Please sign in again to upload this photo. Your draft is still here.';
  }
  return 'This photo could not be uploaded. Your draft is still here. Please try again.';
}
