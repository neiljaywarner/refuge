import 'package:flutter/foundation.dart';

/// Tenant-overridable copy for [RefugeImageCropPage], defaulting to Belong 1.0 strings.
@immutable
class ImageCropCopy {
  const ImageCropCopy({
    this.title = 'Crop photo',
    this.cancelTooltip = 'Cancel crop',
    this.zoomHint = 'Pinch or drag to frame the photo',
    this.confirmLabel = 'Use this crop',
    this.failureMessage = 'Could not crop that photo.',
  });

  final String title;
  final String cancelTooltip;
  final String zoomHint;
  final String confirmLabel;
  final String failureMessage;
}
